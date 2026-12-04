module "cert_manager_istio_csr" {
  source = "../../../../tofu/modules/kubernetes/cert-manager/regional/istio-csr"

  cluster_id                                  = "docker-desktop"
  tls_self_signed_cert_cert_manager_root_cert = var.root_certificate
  tls_self_signed_cert_cert_manager_root_key  = var.root_key
}
