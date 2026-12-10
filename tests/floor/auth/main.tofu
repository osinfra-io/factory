# authentik Group
# https://search.opentofu.org/provider/goauthentik/authentik/latest/docs/resources/group

resource "authentik_group" "floor_approvers" {
  name  = var.approver_group
  users = local.approver_user_ids
}

# authentik User
# https://search.opentofu.org/provider/goauthentik/authentik/latest/docs/resources/user

resource "authentik_user" "floor_verify" {
  email    = local.verify_email
  groups   = local.verify_group_ids
  name     = "floor verification"
  username = var.username

  # The approver group owns this user's membership in that group.
  lifecycle {
    ignore_changes = [groups]
  }
}

# The visitor authenticates but holds no approver group, so floor-api must refuse its mutations.
resource "authentik_user" "floor_visitor" {
  email    = local.visitor_email
  groups   = [data.authentik_group.all.id]
  name     = "floor visitor"
  username = var.visitor_username
}
