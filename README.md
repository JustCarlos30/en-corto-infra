# En Corto · infra

La infraestructura de En Corto como código: Terraform sobre AWS y MongoDB Atlas. Es uno de los cinco repos de En Corto; el producto completo, los diagramas de arquitectura y el estado del proyecto están en el repo padre: [JustCarlos30/en-corto](https://github.com/JustCarlos30/en-corto) (`README`, `AGENTS.md` y `docs/`).

## Qué es En Corto

Una nueva forma de cobrar con CoDi: En Corto le cobra a toda la agenda de una profesional independiente (terapeutas, dentistas, nutriólogas…), cita por cita, y el pago aparta la cita. Ella pide y aprueba desde la app o la web; un equipo de agentes arma cada cobro y nada que toque a un paciente o a un cobro se ejecuta sin su «sí». Sus pacientes no instalan nada: reciben su cita por WhatsApp y pagan con CoDi desde la app de su banco; el dinero va directo a la cuenta de ella. Solo cuando el banco confirma el pago, a ella le llega «¡Ya cayó!».

## Qué hace este repo

Es el lugar donde vive «la nube» de En Corto. La profesional no lo ve, pero gracias a él:

- el **servidor** (api y worker del [backend](https://github.com/JustCarlos30/en-corto-backend)) corre en AWS, detrás de HTTPS, con un firewall y con cada servicio viendo solo sus propios secretos;
- la **web** ([dashboard](https://github.com/JustCarlos30/en-corto-dashboard)) se sirve en `/app/`, en el mismo origen que la API;
- el **sitio público** ([landing](https://github.com/JustCarlos30/en-corto-landing)) tiene su bucket y su CDN;
- **MongoDB Atlas** tiene un usuario por servicio con los permisos mínimos. El del api **no puede escribir cobros**: así un api comprometido no puede acreditar ni alterar un pago.

```mermaid
flowchart LR
  subgraph repos["los otros repos"]
    backend["en-corto-backend<br/>api y worker"]
    dashboard["en-corto-dashboard<br/>web"]
    landing["en-corto-landing<br/>sitio"]
  end
  subgraph este["este repo (Terraform)"]
    stacks["aws/bootstrap · foundation<br/>atlas · runtime · site"]
  end
  backend -->|"imágenes (digests)"| infra_ci["GitHub Actions<br/>de este repo"]
  infra_ci --> stacks
  stacks --> aws["AWS<br/>ECS, CloudFront, S3, WAF"]
  stacks --> atlas["MongoDB Atlas"]
  dashboard -->|"build en /app/"| aws
  landing -->|"build"| aws
  pey["pey y Kapso<br/>(servicios externos)"] -->|"webhooks"| aws
```

## Para correrlo

Aquí no se «corre» un servicio: se valida el código de infraestructura, sin credenciales de AWS.

```sh
pnpm install
pnpm setup:tools   # instala gitleaks (hook pre-commit) y Terraform en .tools/bin, con verificación SHA-256
pnpm check         # terraform fmt + init/validate + test de los 5 stacks, y bash -n de los scripts
```

`pnpm check` corre `scripts/aws/check.sh` con proveedores simulados: no toca la cuenta real ni el `.terraform` de un despliegue. La versión de Terraform está fijada en `.terraform-version`. Aplicar de verdad (bootstrap, atlas) es manual y está en el runbook: [`docs/tecnico/aws.md`](docs/tecnico/aws.md).

## Mapa de carpetas

| Ruta | Qué hay |
| --- | --- |
| `aws/bootstrap` | Bucket del estado, OIDC de GitHub y roles de CI y de operador. **Manual** (estado local). Define qué environment de qué repo puede asumir qué rol (`github_environment_subjects`). |
| `aws/foundation` | Red, ALB, WAF, DNS, ECS, ECR (`api`, `worker`), secretos (solo contenedores); sin dominio, CloudFront y el dashboard en `/app/*`. |
| `aws/atlas` | Clúster Atlas y un usuario con rol mínimo por servicio (`users.tf`). **Manual.** |
| `aws/runtime` | Servicios Fargate de api y worker, con imágenes fijadas por digest. |
| `aws/site` | Bucket y CloudFront de la landing. |
| `aws/*/tests/` | Pruebas de Terraform (`*.tftest.hcl`) que fijan las reglas de seguridad. |
| `scripts/aws/` | `check.sh`, planes y configuración para CI, `verify.sh` y comprobación de credenciales temporales. |
| `docs/tecnico/aws.md` | Decisiones, roles y runbook. |

## Configuración

Terraform lee sus variables de archivos `terraform.tfvars` y `backend.tfbackend` (ignorados por git; hay un `*.example` por stack). En CI salen de variables del environment de GitHub; ninguna es secreta, los secretos viven en Secrets Manager.

| Variable | Qué es |
| --- | --- |
| `AWS_ROLE_ARN`, `AWS_REGION` | Rol que asume el workflow por OIDC y región. |
| `TF_STATE_BUCKET`, `TF_STATE_PREFIX`, `STACK_NAME` | Dónde guarda su estado cada stack y el nombre base de los recursos. |
| `RUNTIME_TFVARS_JSON` | Configuración de `runtime`, como **secreto** del environment `release-runtime`: lleva teléfonos, correos y huellas, y los logs de Actions son públicos. |
| `images` (entrada de `runtime`) | Digests de api y worker que manda el backend; `runtime` rechaza imágenes no confiables. |

Qué variables de entorno recibe cada servicio está en `aws/runtime/environment.tf`; sus nombres y significado, en el README del [backend](https://github.com/JustCarlos30/en-corto-backend).

## Qué pasa al mergear a `main`

`release.yml` (ignora `docs/**` y `.md`):

1. **foundation y site**: `infra-check` hace `terraform plan` de solo lectura (environment `infra-plan`); si hay cambios, el job `infra` los aplica con aprobación (environment `release-infra`). Sin cambios, no hace nada.
2. **runtime**: **solo** con imágenes. Llega por el `repository_dispatch` `images-published` que manda el backend al mergear (o por `workflow_dispatch` pegando el JSON de imágenes). Se aplica con aprobación (environment `release-runtime`) y termina con `scripts/aws/verify.sh`. Un merge de este repo sin imágenes no toca `runtime`.
3. **bootstrap y atlas**: ningún workflow los toca; se aplican a mano.

En cada PR, `infra.yml` valida con `pnpm check` y publica un `plan` de solo lectura de foundation y site (los PR de forks no reciben credenciales). Cada repo publica con su propio environment y rol: `release-images` (backend), `release-dashboard`, `release-site` (landing).

## Estado y documentación

- Para agentes de código y quien se suma al repo: [`AGENTS.md`](AGENTS.md).
- Runbook, decisiones, costos y roles: [`docs/tecnico/aws.md`](docs/tecnico/aws.md). Ojo: algunas rutas y nombres de esa guía son anteriores al retiro del panel y de las sesiones por cookie; el código manda.
- Todavía no se ha verificado un pago real con pey de punta a punta; la infraestructura está lista para recibir el webhook, pero eso no está comprobado en producción.
