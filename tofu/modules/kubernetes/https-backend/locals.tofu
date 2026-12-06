locals {
  certificate_name = "${var.deployment_name}-https"

  deployment_patch = {
    apiVersion = "apps/v1"
    kind       = "Deployment"
    metadata = {
      name      = var.deployment_name
      namespace = var.namespace
    }
    spec = {
      template = {
        spec = {
          containers = [{
            name    = "https"
            image   = "nginx:1.28.0-alpine"
            command = ["/bin/sh", "-ec"]
            # nginx reloads mounted certificates without restarting the application container.
            args = [<<-SH
              nginx -g 'daemon off;' &
              nginx_pid=$!
              trap 'kill -QUIT "$nginx_pid"; wait "$nginx_pid"' TERM INT
              while sleep 30; do nginx -t && nginx -s reload; done &
              wait "$nginx_pid"
            SH
            ]
            ports = [{
              containerPort = 8443
              name          = "https"
              protocol      = "TCP"
            }]
            readinessProbe = {
              httpGet = {
                path   = "/healthz"
                port   = 8443
                scheme = "HTTPS"
              }
            }
            resources = {
              requests = { cpu = "10m", memory = "16Mi" }
              limits   = { memory = "64Mi" }
            }
            securityContext = {
              allowPrivilegeEscalation = false
              capabilities             = { drop = ["ALL"] }
              readOnlyRootFilesystem   = true
              runAsNonRoot             = true
              runAsUser                = 101
            }
            volumeMounts = [
              { mountPath = "/etc/nginx/conf.d", name = "https-config", readOnly = true },
              { mountPath = "/etc/backend-tls", name = "https-certificate", readOnly = true },
              { mountPath = "/var/cache/nginx", name = "https-cache" },
              { mountPath = "/var/run", name = "https-run" },
            ]
          }]
          volumes = [
            { configMap = { name = local.certificate_name }, name = "https-config" },
            { name = "https-certificate", secret = { secretName = local.leaf_certificate_name } },
            { emptyDir = {}, name = "https-cache" },
            { emptyDir = {}, name = "https-run" },
          ]
        }
      }
    }
  }

  issuer_name = "${local.certificate_name}-ca"

  leaf_certificate_name = "${local.certificate_name}-leaf"

  nginx_config = <<-CONF
    server {
      listen 8443 ssl;
      ssl_certificate /etc/backend-tls/tls.crt;
      ssl_certificate_key /etc/backend-tls/tls.key;
      ssl_protocols TLSv1.2 TLSv1.3;
      large_client_header_buffers 4 32k;
      location = /healthz { return 200 "ok\n"; }
      location / {
        proxy_pass http://127.0.0.1:${var.upstream_port};
        proxy_http_version 1.1;
        proxy_buffer_size 32k;
        proxy_buffers 8 32k;
        proxy_busy_buffers_size 64k;
        proxy_set_header Host $http_host;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_buffering off;
        proxy_read_timeout 1800s;
        proxy_send_timeout 1800s;
        client_max_body_size 20m;
      }
    }
  CONF

  patch_checksum = var.enabled ? sha256(jsonencode({
    deployment = local.deployment_patch
    nginx      = local.nginx_config
  })) : null

  patch_filename = "${path.root}/.work/${var.deployment_name}-https-patch.yaml"

  patch_filename_output = var.enabled ? local_file.patch.filename : null

  postrender_path = "${path.module}/scripts/post-render.sh"

  service_dns_names = [
    var.deployment_name,
    "${var.deployment_name}.${var.namespace}",
    "${var.deployment_name}.${var.namespace}.svc",
    "${var.deployment_name}.${var.namespace}.svc.cluster.local",
  ]
}
