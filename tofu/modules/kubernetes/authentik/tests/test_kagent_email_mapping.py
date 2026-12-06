"""Verify the email claim consumed by kagent's supported OIDC proxy."""

from pathlib import Path
import re
import textwrap
from types import SimpleNamespace
import unittest


class KagentEmailMappingTest(unittest.TestCase):
    def setUp(self):
        source = (Path(__file__).parents[1] / "config/locals.tofu").read_text()
        match = re.search(
            r"kagent_email_mapping_expression = <<-EOT\n(.*?)\n  EOT",
            source, re.DOTALL,
        )
        self.assertIsNotNone(match)
        self.user = SimpleNamespace(
            email="operator@example.invalid",
            is_active=True,
            attributes={"osinfra_google_email": "operator@example.invalid"},
        )
        namespace = {"request": SimpleNamespace(user=self.user)}
        exec("def mapping():\n" + textwrap.indent(
            textwrap.dedent(match.group(1)), "    ",
        ), namespace)
        self.mapping = namespace["mapping"]

    def test_google_established_email_is_verified(self):
        self.assertEqual(self.mapping(), {
            "email": "operator@example.invalid",
            "email_verified": True,
        })

    def test_unverified_changed_and_inactive_identities_fail_closed(self):
        for attributes, email, active in [
            ({}, "operator@example.invalid", True),
            ({"email_verified": True}, "operator@example.invalid", True),
            ({"osinfra_google_email": "other@example.invalid"}, "operator@example.invalid", True),
            ({"osinfra_google_email": ""}, "", True),
            ({"osinfra_google_email": "operator@example.invalid"}, "operator@example.invalid", False),
        ]:
            with self.subTest(attributes=attributes, email=email, active=active):
                self.user.attributes, self.user.email, self.user.is_active = attributes, email, active
                self.assertFalse(self.mapping()["email_verified"])
