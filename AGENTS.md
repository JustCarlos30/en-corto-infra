# AGENTS.md · en-corto-infra

Guía para agentes de código y para quien se suma al repo. El producto, los diagramas de arquitectura y el estado general están en el repo padre: [JustCarlos30/en-corto](https://github.com/JustCarlos30/en-corto) (`README`, `AGENTS.md`, `docs/`). Aquí solo está lo que pasa dentro de este repo.

## Qué es este repo

La infraestructura de En Corto como código: Terraform en cinco stacks (`aws/bootstrap`, `foundation`, `atlas`, `runtime`, `site`) sobre AWS y MongoDB Atlas, más los scripts y workflows que los aplican. Dónde corre el api y el worker del [backend](https://github.com/JustCarlos30/en-corto-backend), dónde se sirven el [dashboard](https://github.com/JustCarlos30/en-corto-dashboard) y la [landing](https://github.com/JustCarlos30/en-corto-landing), y qué puede hacer cada servicio y cada pipeline.

**En Corto** es una nueva forma de cobrar con CoDi: le cobra a toda la agenda de una profesional independiente en México (terapeutas, dentistas, nutriólogas…), cita por cita, y el pago aparta la cita. Ella pide y aprueba desde la app o la web; un equipo de agentes arma cada cobro y nada que toque a un paciente o a un cobro se ejecuta sin su «sí». Sus pacientes no instalan nada: reciben su cita por WhatsApp y pagan con CoDi desde la app de su banco; el dinero va directo a la cuenta de ella. Solo cuando el banco confirma el pago, a ella le llega «¡Ya cayó!».

## Regla de oro

El modelo o un formulario **propone** → la profesional **aprueba** → el worker **ejecuta** → el servidor **verifica**. Un pago solo cuenta con el webhook firmado del proveedor (pey) **y** una consulta al proveedor que diga `PAID` con id, monto y tipo iguales. El api nunca escribe cobros. Este repo es lo que lo hace cumplir en la infraestructura: permisos que no se pueden saltar aunque el código falle.

## Invariantes de este repo (y qué los hace cumplir)

Todas son pruebas de Terraform (`aws/<stack>/tests/*.tftest.hcl`, las corre `pnpm check`).

| Invariante | Dónde vive y qué la comprueba |
| --- | --- |
| El rol de Atlas del api no tiene INSERT ni UPDATE en `payment_charges`; los cobros los escribe el worker. | `aws/atlas/users.tf`; `panel_minimal_grants` en `aws/atlas/tests/atlas.tftest.hcl`. |
| Un usuario y un rol mínimo por servicio en Atlas; contraseñas de al menos 32 caracteres. | `least_privilege_users`, `reject_short_passwords` (atlas). |
| El api solo guarda el secreto para verificar webhooks de pey; solo el worker tiene la llave para crear cobros y llamar al modelo. | `payments_credentials_separated` en `aws/runtime/tests/runtime.tftest.hcl`. |
| Las imágenes de runtime se fijan por digest y se rechazan las no confiables. | `reject_untrusted_image` (runtime), `immutable_images` (foundation). |
| Ni CI ni el operador de secretos leen valores de secretos; solo el rol de ejecución de cada servicio lee los suyos. | `nobody_reads_secret_values` en `aws/bootstrap/tests/bootstrap.tftest.hcl`, `secrets_split_by_service` (foundation). |
| Cada environment de GitHub solo asume su rol desde su repo (sin cruces); el rol de plan es de solo lectura; los roles de la landing y del dashboard solo tocan lo suyo. | `one_github_environment_per_role`, `no_cross_permissions`, `plan_role_is_read_only`, `site_role_only_touches_the_landing`, `dashboard_role_only_touches_the_dashboard` (bootstrap). |
| Solo entra HTTPS; los webhooks sin sus cabeceras de firma se bloquean en el borde; el WAF va delante. | `only_https_reaches_the_api`, `webhooks_need_signature_headers`, `waf_in_front`, `minimal_egress` (foundation). |
| Los operadores exigen MFA y no valen ARNs de sesión. | `operators_need_mfa`, `reject_session_arn` (bootstrap). |
| El bucket de la landing es privado y solo lo lee CloudFront por HTTPS. | `bucket_is_private`, `only_cloudfront_reads_over_https` (site). |

## Dónde mirar primero

| Si la tarea es… | Empieza en |
| --- | --- |
| Qué puede hacer un pipeline o una persona (roles de IAM) | `aws/bootstrap/github-policies.tf`, `operators.tf`, `github.tf`. |
| Permisos de Mongo por servicio o colecciones nuevas | `aws/atlas/users.tf` (si el backend agrega una colección, falta su permiso aquí y `/v1` arranca en 503). |
| Red, balanceador, WAF, CloudFront, dashboard en `/app/*` | `aws/foundation/` (`load-balancer.tf`, `waf.tf`, `cloudfront.tf`, `dashboard.tf`). |
| Variables de entorno o secretos de api y worker | `aws/runtime/environment.tf`, `variables.tf`; secretos en `aws/foundation/secrets.tf`. |
| Landing | `aws/site/`. |
| Qué dispara un despliegue | `.github/workflows/release.yml`, `infra.yml`; scripts en `scripts/aws/`. |
| Por qué algo es así, runbook, costos | `docs/tecnico/aws.md`. |

## Comandos

```sh
pnpm install
pnpm setup:tools   # gitleaks + Terraform (versión de .terraform-version) en .tools/bin
pnpm check         # terraform fmt -check, init -backend=false, validate y test de los 5 stacks; bash -n de scripts
```

No hay `terraform apply` local en el flujo normal: bootstrap y atlas se aplican a mano con un operador con MFA (runbook en `docs/tecnico/aws.md`), y foundation, site y runtime los aplica el CI. Nunca corras `apply` contra la cuenta real para «probar».

## Cómo se trabaja

- Nunca se commitea a `main`. Todo entra por PR desde una rama `feature|fix|chore|docs|refactor|test|ci|perf|build|hotfix/…` (`promotion.yml` rechaza cualquier otro prefijo).
- Commits convencionales en español con el asunto en minúsculas. commitlint **rechaza** cualquier trailer `Co-Authored-By` (hook local y CI); no lo agregues.
- Repo público: sin secretos, teléfonos, correos ni datos reales. **Tampoco** identificadores del despliegue real: ids de cuenta, ARNs, nombres de bucket, dominios. Usa `<name>`, `<cuenta>` y los `*.example`; los `terraform.tfvars` y `backend.tfbackend` reales están en `.gitignore`.
- Los logs del CI son públicos: los scripts imprimen lo mínimo (`apply` solo muestra el resumen o la línea de error).

## Vocabulario

Dilo como lo ve la profesional: «Por aprobar» (no «Planes»), «equipo» (no «asistente»), «¡Ya cayó!», «Van X de N», «Sin cobros todavía». El equipo: En Corto (la nube), La Agenda, El Recordatorio, Memoria, Quién es quién y El Banco (no es IA: solo cuenta lo que el banco confirma). En este repo casi no se ve, pero cuida los textos de documentación.

## Lo retirado: no se reintroduce

- El código por WhatsApp como forma de entrar y el flujo de la profesional por WhatsApp (WhatsApp es solo para el paciente).
- El panel viejo y las sesiones por cookie. Las reglas del balanceador y la guía `docs/tecnico/aws.md` todavía nombran rutas de aquella época (`/vincular`, `/panel*`, `/conectar*`, `/auth/*`) y la «cookie del panel»; el backend las retira en su PR #30. No agregues rutas nuevas de ese tipo; quítalas cuando #30 esté en `main`.

## Trampas conocidas

- **Un merge puede aplicar infraestructura real.** Al mergear a `main`, `release.yml` hace plan y aplica foundation y site (con aprobación del environment `release-infra`) si cambian. Un cambio solo de docs (`docs/**`, `.md`) no dispara nada.
- **`runtime` solo se aplica con imágenes** (dispatch del backend o ejecución manual con el JSON). No esperes que un merge aquí lo cambie.
- **Atlas y bootstrap no están en ningún workflow.** Un cambio en `aws/atlas` o `aws/bootstrap` no llega solo: hay que aplicarlo a mano y avisar.
- **El backend depende de este repo** (permisos de colecciones, variables de runtime, rutas del balanceador) y este de aquel (nombres de variables, colecciones). Un cambio en uno suele exigir el PR gemelo en el otro.
- **Los environments de GitHub son parte del código:** `github_environment_subjects` en `aws/bootstrap` dice qué repo puede asumir qué rol; si agregas un pipeline, agrega su environment y su prueba.
- **Salidas públicas.** Si una variable, un `output` o un mensaje de error pudiera imprimir un id de cuenta o un secreto en el log del CI, hay que enmascararlo.
- **Documentación vieja.** `docs/tecnico/aws.md` enlaza a `../guia/…` y `README.md` del repo padre que no existen aquí; su lista de rutas del ALB es anterior al retiro del panel.
