module "agent_substrate" {
  source = "../../../../regional"

  namespace            = "ate-system"
  object_store_backend = "rustfs"
  rustfs_access_key    = "test-access"
  rustfs_secret_key    = "test-secret"
}
