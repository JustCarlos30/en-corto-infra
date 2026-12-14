# En Corto · infra

Terraform de En Corto en AWS (y MongoDB Atlas). Parte del monorepo [en-corto](https://github.com/JustCarlos30/en-corto) (submodule `infra/`).

| Stack | Qué crea |
|---|---|
| `aws/bootstrap` | Bucket del estado, OIDC de GitHub y roles de CI/operador. **Manual** (estado local). |
| `aws/foundation` | Red, ALB, WAF, DNS, ECS, ECR (`api`, `worker`), secretos; sin dominio, CloudFront y el dashboard en `/app/*`. |
| `aws/atlas` | Clúster Atlas y un usuario/rol mínimo por servicio. **Manual.** |
| `aws/runtime` | Servicios Fargate de api y worker, imágenes fijadas por digest. |
| `aws/site` | Bucket y CloudFront de la landing. |

Detalle y runbook: [docs/tecnico/aws.md](docs/tecnico/aws.md).

## Cómo llega cada repo a AWS

- **en-corto-backend** publica imágenes en ECR (environment `release-images`) y dispara aquí `repository_dispatch` `images-published` con los digests → `release.yml` aplica `runtime` (con aprobación).
- **en-corto-landing** publica su `dist/` en el bucket de `site` (environment `release-site`).
- **en-corto-dashboard** publica su build en `s3://<bucket>/app/` de foundation, mismo origen que la API (environment `release-dashboard`).
- **este repo**: en cada merge a `main`, plan y apply (con aprobación) de `foundation` y `site`.

Cada environment solo puede asumir su rol desde su repo: `github_environment_subjects` en `aws/bootstrap`.

```sh
pnpm install && pnpm setup:tools
pnpm check     # fmt + validate + tests de los 5 stacks, sin credenciales
```
