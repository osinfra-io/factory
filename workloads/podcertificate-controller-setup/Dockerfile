FROM alpine:3.21

# Generic tool image for the one-time Jobs that create Agent Substrate's PodCertificate CA/JWT
# pools and identity material with kubectl-ate before the substrate-podcert signer controller and
# the agent-substrate/kagent Helm releases come up. The setup logic itself is mounted in from a
# ConfigMap by the calling Tofu stage (see tofu/runtime/podcertificate-controller/regional and
# tofu/runtime/agent-substrate/regional), not baked into this image, so a script change does not
# require republishing it.
# https://kagent.dev/docs/kagent/latest/setup/installation/#set-up-certificates-and-identity

ARG KUBECTL_VERSION=1.37.0
ARG KUBECTL_SHA256=6129359f4e1f3848a5572ccb0b26cf28b8ca08cef38c95a765b2f64a2c961a2f
ARG SUBSTRATE_VERSION=1.0.1
ARG KUBECTL_ATE_SHA256=455a3c465e9473575083cb54d5646eac0ba6f299f8e1b7e42077a3997c17afaa

RUN apk add --no-cache bash curl jq openssl \
  && curl -fsSL -o /usr/local/bin/kubectl \
    "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" \
  && echo "${KUBECTL_SHA256}  /usr/local/bin/kubectl" | sha256sum -c - \
  && curl -fsSL -o /usr/local/bin/kubectl-ate \
    "https://github.com/kagent-dev/substrate/releases/download/v${SUBSTRATE_VERSION}/kubectl-ate-linux-amd64" \
  && echo "${KUBECTL_ATE_SHA256}  /usr/local/bin/kubectl-ate" | sha256sum -c - \
  && chmod +x /usr/local/bin/kubectl /usr/local/bin/kubectl-ate

# Create a non-root user for security purposes

RUN addgroup -S podcertificate-controller-setup && adduser -S podcertificate-controller-setup -G podcertificate-controller-setup
USER podcertificate-controller-setup

ENTRYPOINT ["bash"]
