# Escribe la URI de cada servicio en su secreto; el valor no queda en el estado.
resource "aws_secretsmanager_secret_version" "mongo" {
  for_each  = toset(["api", "worker"])
  secret_id = local.foundation.secret_arns["${each.key}-mongo-uri"]
  secret_string_wo = format("mongodb+srv://%s:%s@%s/yacayo?authSource=admin&authMechanism=SCRAM-SHA-256&tls=true&retryWrites=false",
    urlencode(mongodbatlas_database_user.runtime[each.key].username),
    replace(urlencode(var.mongo_passwords[each.key]), "+", "%20"),
    trimprefix(mongodbatlas_advanced_cluster.test.connection_strings.standard_srv, "mongodb+srv://")
  )
  secret_string_wo_version = var.credential_revision
}

output "cluster_name" {
  value = mongodbatlas_advanced_cluster.test.name
}
