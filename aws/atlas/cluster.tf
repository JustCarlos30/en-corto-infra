resource "mongodbatlas_advanced_cluster" "test" {
  project_id                     = var.atlas_project_id
  name                           = local.name
  cluster_type                   = "REPLICASET"
  termination_protection_enabled = true
  replication_specs = [{
    region_configs = [{
      electable_specs       = { instance_size = "M0" }
      provider_name         = "TENANT"
      backing_provider_name = "AWS"
      region_name           = var.atlas_region
      priority              = 7
    }]
  }]
  lifecycle { prevent_destroy = true }
}

# Decisión: sin IP fija de salida (ni NAT), Atlas acepta cualquier origen. La
# protección son usuarios por servicio con rol mínimo, contraseñas largas y TLS.
resource "mongodbatlas_project_ip_access_list" "runtime" {
  project_id = var.atlas_project_id
  cidr_block = "0.0.0.0/0"
  comment    = "Fargate sin IP fija; acceso por credenciales y TLS"
}
