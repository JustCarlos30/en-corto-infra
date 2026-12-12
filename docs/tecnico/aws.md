# AWS y Terraform para En Corto

> 🛠️ **Referencia técnica** · [Índice técnico](README.md) · Explicación sin tecnicismos: [guía](../guia/05-arquitectura.md)

Infraestructura mínima para correr la API y el worker en AWS con Atlas M0. Todo vive en [`infra/aws`](../../infra/aws) en cuatro capas que se aplican en orden; cada una guarda su estado en S3.

| Capa | Qué crea |
| --- | --- |
| [`bootstrap`](../../infra/aws/bootstrap) | Bucket S3 del estado (versionado, cifrado, sin acceso público, bloqueo con `use_lockfile`), proveedor OIDC de GitHub y los roles IAM de CI y de operador. |
| [`foundation`](../../infra/aws/foundation) | ECR (un repositorio por servicio, etiquetas inmutables), Secrets Manager (solo contenedores), rol de ejecución por servicio, clúster ECS, logs (14 días), ALB con HTTPS, certificado ACM y alias en Route 53. |
| [`atlas`](../../infra/aws/atlas) | Clúster M0 respaldado en AWS, un usuario y rol mínimo por servicio, y la URI de cada uno escrita en su secreto sin quedar en el estado. |
| [`runtime`](../../infra/aws/runtime) | Definiciones de tarea y servicios ECS Fargate de API y worker, con imágenes fijadas por digest. |

## Decisiones

- **Región us-east-2 (Ohio).** La cuenta usa el modo de proyectos de AWS (Builder ID), cuya política de organización solo permite operar en la región del proyecto; en otras regiones hasta las lecturas se rechazan. IAM es global. Atlas sigue en `US_EAST_1` porque corre en la cuenta de MongoDB (~12 ms de latencia).

- **Tráfico cerrado.**
  - Entrada: solo HTTPS (443) al ALB; no hay puerto 80. El ALB reenvía únicamente las rutas públicas (`/health`, `/vincular`, `/vincular.js`, `/portal.css`, `/auth/me`, `/auth/logout`, `/login/start`, `/login/callback`, `/panel*`, `/conectar*`, `/oauth/*`, `/alta*`, `/webhooks/kapso`, `/webhooks/pey`); cualquier otra recibe 404 sin tocar la app. Envía HSTS, descarta cabeceras inválidas y usa mitigación de desync estricta.
  - WAF delante del ALB: reputación de IP, entradas maliciosas conocidas y reglas comunes de AWS; límite por IP cada 5 minutos de 300 peticiones en el acceso (`access_rate_limit`) y 3000 en los webhooks (`webhook_rate_limit`).
  - Webhooks: el WAF bloquea en el borde cualquier petición a `/webhooks/kapso` que no sea POST con `x-webhook-signature`, y a `/webhooks/pey` que no sea POST con `webhook-id`, `webhook-timestamp` y `webhook-signature`. La firma en sí (HMAC, ventana de 5 minutos en pey) la verifica la app, porque requiere el secreto y el cuerpo exacto; no hace falta un API Gateway para eso.
  - Ataques de red masivos: AWS Shield Standard protege el ALB sin costo ni configuración.
  - La API solo acepta tráfico del ALB y el worker no acepta ninguno.
  - Salida: API y worker solo abren TCP 443 (Kapso, pey, LLM, ECR, Secrets Manager, logs) y 27017 (Atlas).
- **Sin VPC propia ni NAT.** Se usa la VPC por defecto; las tareas tienen IP pública para salir, pero ningún puerto de entrada.
- **Atlas abierto a internet (`0.0.0.0/0`).** Sin IP fija de salida no hay lista útil. La protección es un usuario por servicio con permisos mínimos, contraseñas de al menos 32 caracteres y TLS. Si más adelante hace falta IP fija: NAT Gateway + Elastic IP (unos 35 USD/mes).
- **HTTPS obligatorio, con o sin dominio.** La app rechaza un `BUSINESS_PUBLIC_ORIGIN` sin HTTPS en modo live, y Kapso/pey envían webhooks a esa URL.
  - **Sin dominio (por defecto):** CloudFront da la URL HTTPS (`https://dxxxx.cloudfront.net`) sin caché. El ALB solo acepta HTTP desde las IPs de origen de CloudFront y cada regla exige una cabecera secreta que solo CloudFront envía; lo demás recibe 404. Una CloudFront Function escribe la IP real del visitante en `x-viewer-ip` y el WAF cuenta los límites por esa IP. Límites conocidos: el tramo CloudFront → ALB va por HTTP dentro de la red de AWS, y la regla de reputación de IP del WAF solo ve IPs de CloudFront.
  - **Con dominio:** `domain_name` + `hosted_zone_id` en foundation. El ALB sirve HTTPS con certificado ACM y CloudFront no se crea. Route 53 no vende dominios en esta cuenta (su API vive en us-east-1): se compran en otro registrador y se delegan a una zona de Route 53.
- **Sin alarmas ni presupuesto.** El monitoreo de `/health` queda del lado del operador. Solo hay logs de contenedores y el chequeo de salud del ALB, que decide a qué tarea enrutar.
- **Secretos.** Terraform crea los contenedores; los valores se cargan con la consola o `aws secretsmanager put-secret-value`. Cada servicio lee solo los suyos: la API verifica firmas (Kapso, pey) y el worker crea cobros, envía mensajes y llama al modelo. ECS lee los valores al arrancar cada tarea: tras cambiar uno, incrementa `secrets_revision` en runtime y aplica.

Costo aproximado en reposo: ALB ~18 USD/mes, WAF ~13 USD/mes (ACL, 7 reglas y peticiones), dos tareas Fargate de 0.25 vCPU/512 MiB ~18 USD/mes, dos IPv4 públicas ~7 USD/mes; Atlas M0, ECR y logs quedan en centavos con poco uso.

## Credenciales: solo temporales y un rol por tarea

No existe ninguna access key de larga duración. Las personas entran con SSO o con un usuario con MFA y asumen un rol; GitHub Actions usa OIDC. Toda sesión dura como máximo una hora, y `scripts/aws/assert-temporary-credentials.sh` rechaza credenciales sin token de sesión.

| Rol | Quién lo asume | Puede | No puede |
| --- | --- | --- | --- |
| `<name>-github-images` | Job `images` de [release](../../.github/workflows/release.yml), solo desde el environment `release-images` | Subir imágenes a los repositorios ECR del proyecto | Leer estado, desplegar, tocar IAM |
| `<name>-github-runtime` | Job `runtime`, solo desde el environment `release-runtime` | Leer el estado de foundation, escribir el de runtime, registrar definiciones de tarea y actualizar servicios ECS, pasar los roles de ejecución a ECS | Publicar imágenes, tocar red, WAF, secretos o IAM |
| `<name>-github-plan` | Job `plan` de [infrastructure](../../.github/workflows/infra.yml) en PRs del repo y `infra-check` del release, desde el environment `infra-plan` | Leer (ReadOnlyAccess) para `terraform plan` sin lock | Leer valores de secretos, escribir estado, cambiar nada |
| `<name>-github-infra` | Job `infra` del release, desde `release-infra` | Aplicar foundation y site (mismos límites que el operador infra) | Leer secretos, tocar el bootstrap o el bucket de estado |
| `<name>-operator-secrets` | Personas en `operator_arns`: usuario IAM con MFA o rol de SSO | Cargar o rotar valores en `<name>/*` | Leer valores, borrar secretos |
| `<name>-operator-infra` | Personas en `operator_arns`: usuario IAM con MFA o rol de SSO | Aplicar foundation y atlas (PowerUserAccess; IAM solo sobre los roles de ejecución) | Leer valores de secretos, cambiar el bucket de estado, tocar los roles de bootstrap |
| `<name>-api-execution`, `<name>-worker-execution` | ECS al arrancar cada tarea | Descargar su imagen, escribir sus logs, leer sus propios secretos | Leer los secretos del otro servicio |

Solo el rol de ejecución de cada servicio lee valores de secretos. Bootstrap lo aplica una vez una identidad administradora con MFA, porque crea los roles anteriores.

Perfiles locales en `~/.aws/config` (con SSO, cambia `source_profile` por el perfil de SSO y quita `mfa_serial`):

```ini
[profile encorto-infra]
role_arn       = <operator_role_arns.infra>
source_profile = <tu perfil base>
mfa_serial     = arn:aws:iam::<cuenta>:mfa/<dispositivo>
duration_seconds = 3600

[profile encorto-secrets]
role_arn       = <operator_role_arns.secrets>
source_profile = <tu perfil base>
mfa_serial     = arn:aws:iam::<cuenta>:mfa/<dispositivo>
```

En GitHub crea los environments `release-images` y `release-runtime` (con protección: solo `main` y revisor obligatorio) y define sus variables:

| Environment | Variables |
| --- | --- |
| `release-images` | `AWS_ROLE_ARN` (`github_role_arns.images`), `AWS_REGION`, `IMAGE_REPOSITORIES` (salida `image_repositories` de foundation, en JSON) |
| `release-runtime` | `AWS_ROLE_ARN` (`github_role_arns.runtime`), `AWS_REGION`, `TF_STATE_BUCKET`, `TF_STATE_PREFIX`, `RUNTIME_TFVARS_JSON` (el `terraform.tfvars` de runtime en JSON, sin `images`) |
| `infra-plan` (sin revisor ni restricción de rama: solo lectura) | `AWS_ROLE_ARN` (`github_role_arns.plan`), `AWS_REGION`, `TF_STATE_BUCKET`, `TF_STATE_PREFIX`, `STACK_NAME` |
| `release-infra` (solo `main` y revisor) | `AWS_ROLE_ARN` (`github_role_arns.infra`), `AWS_REGION`, `TF_STATE_BUCKET`, `TF_STATE_PREFIX`, `STACK_NAME` |

Ninguna es secreta: los secretos viven solo en Secrets Manager.

## Requisitos

Linux x86_64, AWS CLI v2, Docker, Node y Python 3. Terraform verificado:

```sh
pnpm setup:tools                  # gitleaks 8.30.1 y Terraform 1.14.0 en .tools/bin
bash scripts/aws/check.sh         # fmt, validate y tests con proveedores simulados
```

Atlas necesita `MONGODB_ATLAS_PUBLIC_KEY` y `MONGODB_ATLAS_PRIVATE_KEY` de un proyecto dedicado sin otro M0.

## Desplegar

Copia cada `*.example` sin el sufijo y rellénalo; esos archivos están ignorados por Git.

```sh
tf=.tools/bin/terraform
# Una vez, como administrador con MFA: estado, OIDC y roles.
$tf -chdir=infra/aws/bootstrap init && $tf -chdir=infra/aws/bootstrap apply

# Terraform no sabe asumir un rol desde una sesión de `aws login`;
# scripts/aws/as.sh deja que la CLI resuelva el perfil y le pasa las
# credenciales temporales: scripts/aws/as.sh encorto-infra <comando>.

for stack in foundation atlas runtime site; do
  scripts/aws/as.sh encorto-infra $tf -chdir=infra/aws/$stack init -backend-config=backend.tfbackend
done

scripts/aws/as.sh encorto-infra $tf -chdir=infra/aws/foundation apply   # con dominio, espera a ACM
# Con AWS_PROFILE=encorto-secrets: carga los secretos de Kapso, pey y LLM.
export TF_VAR_mongo_passwords='{"api":"…","worker":"…"}'
$tf -chdir=infra/aws/atlas apply
scripts/aws/as.sh encorto-infra $tf -chdir=infra/aws/site apply      # landing: bucket privado + CloudFront
```

El workflow **release** corre solo al mergear a `main` (salvo cambios de solo documentación) y también a mano (Actions → release → Run workflow). Cada job pide tu aprobación en su environment:

1. **`infra-check`** (solo lectura): planea foundation y site y publica en el resumen del run **qué recursos cambian**, sin valores (el repo y sus logs son públicos).
2. **`infra`**: solo si hubo cambios; los aplica con el rol `github-infra`.
3. **`images`** publica las imágenes; **`runtime`** aplica runtime y corre `verify.sh` (`/health`, `/panel`, `/acceso` → 404, `/auth/me`, `/templates`); **`site`** publica la landing.

En cada PR que toca `infra/`, el job `plan` de *infrastructure* publica el mismo resumen. **Bootstrap y Atlas siguen manuales:** bootstrap crea los roles de CI (no puede aplicarse a sí mismo) y Atlas necesita llaves de organización y contraseñas que no viven en GitHub. Si un cambio agrega permisos en [`users.tf`](../../infra/aws/atlas/users.tf), **aplica Atlas antes de mergear**: release no lo hace. Lo que dependa de esos permisos debe abrirse como opcional (el API y el worker lo apagan y avisan en el log) para que un orden equivocado no tumbe el servicio.

El worker se despliega con `minimum_healthy_percent = 0`: unos segundos sin worker mientras arranca la versión nueva. Es aceptable porque procesa colas en Mongo; nada se pierde, solo se atrasa.

La landing (`apps/landing`, Astro estático) se publica en el job `site` del mismo workflow, desde el environment `release-site`: `astro build`, `scripts/aws/publish-site.sh` sube `dist/` al bucket privado (assets `_astro/` con caché de un año, HTML con cinco minutos) e invalida CloudFront. Variables del environment: `AWS_ROLE_ARN` (`github_role_arns.site`), `AWS_REGION`, `SITE_BUCKET` y `SITE_DISTRIBUTION_ID` (outputs de `site`) y, opcionales, `SITE_URL` y las `PUBLIC_*` de la landing.

Después configura en Kapso y pey los webhooks hacia `https://<dominio>/webhooks/kapso` y `https://<dominio>/webhooks/pey`, y prueba Entrar → Ayuda → Uso → Salir en WhatsApp ([flujos](flujos-whatsapp.md)).

## Operar

- **Atlas M0 solo acepta SCRAM-SHA-1.** La URI no fija `authMechanism`; el driver lo negocia. Forzar `SCRAM-SHA-256` da `AtlasError 8000 bad auth` aunque la contraseña sea correcta.
- **Rotar las contraseñas de Mongo:** sube `credential_revision` en `infra/aws/atlas/terraform.tfvars`, aplica con un `TF_VAR_mongo_passwords` nuevo y reinicia los servicios con `aws ecs update-service --force-new-deployment`.

- **`Not authorized to perform sts:AssumeRoleWithWebIdentity` en el release:** GitHub usa sujetos inmutables por defecto (`repo:dueño@ID/nombre@ID:…`). Consulta el prefijo con `gh api repos/<dueño>/<nombre>/actions/oidc/customization/sub` (`sub_claim_prefix`), ponlo en `github_subject_prefix` del bootstrap y vuelve a aplicarlo.

- **Errores `lookup …: i/o timeout` en Terraform:** el resolvedor propio de Go a veces falla con routers que anuncian DNS IPv4 e IPv6. Usa el del sistema: `GODEBUG=netdns=cgo` (en fish, `set -x GODEBUG netdns=cgo`).
- **Clúster de Atlas creado pero ausente del estado** (la creación se cortó a medias): impórtalo antes de reintentar, o Atlas rechazará el nombre duplicado: `terraform -chdir=infra/aws/atlas import mongodbatlas_advanced_cluster.test <project_id>-encorto-test`.

- **Nueva versión:** workflow release. ECS reemplaza las tareas; si la nueva no queda sana, el circuit breaker revierte.
- **Pausar el worker:** `worker_instances = 0`. **Apagar la API:** `api_instances = 0` (los webhooks fallarán).
- **Rotar contraseñas de Mongo:** nuevas contraseñas, `credential_revision + 1` en atlas, aplicar atlas y luego runtime con `secrets_revision + 1`.
- **Logs:** `aws logs tail /ecs/<name>/api --follow` (o `worker`).
