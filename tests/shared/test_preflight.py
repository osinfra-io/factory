"""Verify preflight only initializes an empty cluster fixture."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


MOCK = r"""#!/usr/bin/env python3
import os
from pathlib import Path
import sys

tool = Path(sys.argv[0]).name
args = sys.argv[1:]
if tool == "docker":
    if args[0] == "inspect":
        print("desktop")
    elif args[0] == "exec":
        print("shared")
elif tool == "helm":
    required = {"--deployed", "--failed", "--pending", "--uninstalling"}
    if not required.issubset(args):
        sys.exit("Helm query omitted release statuses")
    if {"--uninstalled", "--superseded"}.intersection(args):
        sys.exit("Helm query included historical releases")
    if os.environ["HELM_RESULT"] == "error":
        sys.exit("Helm listing failed")
    if os.environ["HELM_RESULT"] in {"deployed", "failed", "pending", "uninstalling"}:
        print("existing-release")
elif tool == "kubectl":
    if args == ["config", "current-context"]:
        print("docker-desktop")
    elif "--raw=/readyz" in args:
        pass
    elif "nodes" in args:
        print("desktop-control-plane")
    elif "configmap" in args and "get" in args:
        sys.exit(1)
    elif "namespaces" in args:
        print("default kube-system kube-public kube-node-lease local-path-storage")
    elif "pods,deployments,replicasets,statefulsets,daemonsets,jobs,cronjobs" in args:
        if os.environ.get("DEFAULT_WORKLOAD"):
            print(os.environ["DEFAULT_WORKLOAD"])
    elif "crds" in args:
        pass
    elif "create" in args:
        Path(os.environ["CLAIM_MARKER"]).touch()
else:
    sys.exit("Unexpected command")
"""


class PreflightTests(unittest.TestCase):
    def test_only_empty_cluster_initializes_and_cleans_fixture_workdirs(self):
        source = Path(__file__).parent
        scenarios = ("empty", "deployed", "failed", "pending", "uninstalling", "error", "workload")
        for result in scenarios:
            with self.subTest(result=result), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                shared = root / "tests" / "shared"
                shared.mkdir(parents=True)
                shutil.copy(source / "preflight.sh", shared / "preflight.sh")
                shutil.copy(source / "owner.sh", shared / "owner.sh")
                workdirs = []
                for component in ("istio", "factory-health", "authentik", "agentgateway", "agent-substrate", "kagent", "openbao", "floor"):
                    workdir = root / "tests" / component / ".work"
                    workdir.mkdir(parents=True)
                    (workdir / "state").touch()
                    workdirs.append(workdir)

                mock = root / "mock"
                mock.write_text(MOCK.replace("#!/usr/bin/env python3", f"#!{sys.executable}"))
                mock.chmod(0o755)
                for tool in ("docker", "helm", "kubectl"):
                    shutil.copy(mock, root / tool)
                for tool in ("curl", "jq", "openssl", "python3", "tofu"):
                    executable = root / tool
                    executable.write_text("#!/usr/bin/env bash\nexit 0\n")
                    executable.chmod(0o755)
                marker = root / "claim"
                run = subprocess.run(
                    ["bash", str(shared / "preflight.sh")],
                    env={
                        **os.environ,
                        "PATH": f"{root}:{os.environ['PATH']}",
                        "CLAIM_MARKER": str(marker),
                        "HELM_RESULT": result,
                        "DEFAULT_WORKLOAD": (
                            "deployment.apps/manual-app" if result == "workload" else ""
                        ),
                    },
                    text=True, capture_output=True, check=False,
                )
                if result == "empty":
                    self.assertEqual(run.returncode, 0, run.stderr)
                    self.assertTrue(marker.exists())
                    self.assertTrue(all(not workdir.exists() for workdir in workdirs))
                else:
                    self.assertNotEqual(run.returncode, 0)
                    self.assertFalse(marker.exists())
                    self.assertTrue(all(workdir.joinpath("state").exists() for workdir in workdirs))
                    if result in {"deployed", "failed", "pending", "uninstalling"}:
                        self.assertIn("Existing Helm installations", run.stderr)
                    elif result == "error":
                        self.assertIn("Helm listing failed", run.stderr)
                    else:
                        self.assertIn("Existing workloads in the default namespace", run.stderr)


class SetupPrerequisiteTests(unittest.TestCase):
    def test_prerequisites_are_checked_before_preflight(self):
        source = Path(__file__).parent.parent / "setup.sh"
        scenarios = {
            "oauth_id": "TF_VAR_google_oauth_client_id",
            "oauth_secret": "TF_VAR_google_oauth_client_secret",
            "email": "git config user.email",
            "github": "No GitHub token",
            "branch": "Set FLOOR_CONFIG_REF",
            "remote": "Cannot find Floor configuration branch",
            "success": None,
            "override": None,
        }
        for scenario, expected in scenarios.items():
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                tests_dir = root / "tests"
                tests_dir.mkdir()
                shutil.copy(source, tests_dir / "setup.sh")
                marker = root / "preflight-ran"
                for stage in (
                    "shared/preflight.sh", "istio/setup.sh", "factory-health/setup.sh", "authentik/setup.sh",
                    "istio/apply-auth.sh", "istio/apply-routes.sh", "factory-health/apply-routes.sh", "agentgateway/setup.sh",
                    "agent-substrate/setup.sh", "kagent/setup.sh", "openbao/setup.sh",
                    "floor/setup.sh",
                ):
                    script = tests_dir / stage
                    script.parent.mkdir(parents=True, exist_ok=True)
                    script.write_text('#!/usr/bin/env bash\ntouch "$STAGE_MARKER"\n')
                    script.chmod(0o755)
                mock = root / "mock"
                mock.write_text(
                    f"#!{sys.executable}\n"
                    "import os, pathlib, sys\n"
                    "tool = pathlib.Path(sys.argv[0]).name\n"
                    "args = sys.argv[1:]\n"
                    "scenario = os.environ['SCENARIO']\n"
                    "if args[:1] == ['-C'] and pathlib.Path(args[1]).resolve() != pathlib.Path(os.environ['EXPECTED_REPO_ROOT']):\n"
                    "    sys.exit('wrong repository root')\n"
                    "if tool == 'gh':\n"
                    "    sys.exit(1 if scenario == 'github' else 0)\n"
                    "if 'user.email' in args:\n"
                    "    print('' if scenario == 'email' else 'test@example.com')\n"
                    "elif 'branch' in args:\n"
                    "    print('' if scenario == 'branch' else 'test-branch')\n"
                    "elif 'ls-remote' in args:\n"
                    "    pathlib.Path(os.environ['REMOTE_ARGS']).write_text('\\n'.join(args))\n"
                    "    sys.exit(1 if scenario == 'remote' else 0)\n"
                    "else:\n"
                    "    sys.exit(1)\n"
                )
                mock.chmod(0o755)
                for tool in ("git", "gh"):
                    shutil.copy(mock, root / tool)
                env = {
                    **os.environ,
                    "PATH": f"{root}:{os.environ['PATH']}",
                    "SCENARIO": scenario,
                    "STAGE_MARKER": str(marker),
                    "REMOTE_ARGS": str(root / "remote-args"),
                    "EXPECTED_REPO_ROOT": str(root),
                    "TF_VAR_google_oauth_client_id": "" if scenario == "oauth_id" else "client",
                    "TF_VAR_google_oauth_client_secret": "" if scenario == "oauth_secret" else "secret",
                    "FLOOR_CONFIG_REPO": "https://example.com/factory",
                    "FLOOR_CONFIG_REF": "custom-branch" if scenario == "override" else "",
                }
                run = subprocess.run(
                    ["bash", str(tests_dir / "setup.sh")],
                    env=env, text=True, capture_output=True, check=False,
                )
                if expected:
                    self.assertNotEqual(run.returncode, 0)
                    self.assertIn(expected, run.stderr)
                    self.assertFalse(marker.exists())
                else:
                    self.assertEqual(run.returncode, 0, run.stderr)
                    self.assertTrue(marker.exists())
                    branch = "custom-branch" if scenario == "override" else "test-branch"
                    self.assertIn(
                        f"--heads\nhttps://example.com/factory\n{branch}",
                        (root / "remote-args").read_text(),
                    )


class FloorFluxSetupTests(unittest.TestCase):
    def test_flux_setup_selects_public_or_existing_app_secret(self):
        source = Path(__file__).parent.parent / "floor" / "setup.sh"
        for scenario in ("public", "app", "create", "missing", "incomplete"):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                floor = root / "tests" / "floor"
                shared = root / "tests" / "shared"
                floor.mkdir(parents=True)
                shared.mkdir()
                shutil.copy(source, floor / "setup.sh")
                (shared / "cluster.sh").write_text(
                    'OWNER_VALUE=test\n'
                    'assert_docker_desktop_kind_cluster() { :; }\n'
                    'assert_local_gateway_stack_owner() { :; }\n'
                    'kubectl() {\n'
                    '  if [ "$1 $2" = "get secret" ] && [ "$SCENARIO" = missing ]; then return 1; fi\n'
                    '  if [ "$1" = apply ]; then cat >/dev/null; fi\n'
                    '}\n'
                    'tofu_stage() {\n'
                    '  printf "%s|%s|%s|%s\\n" "$*" "$TF_VAR_flux_sync_url" '
                    '"$TF_VAR_flux_sync_ref" "${TF_VAR_flux_github_app_secret_name:-}" >>"$STAGE_LOG"\n'
                    '  if [ "$2" = apply ] && [[ "$*" != *"-target="* ]]; then return 42; fi\n'
                    '}\n'
                )
                mock = root / "mock"
                mock.write_text(
                    '#!/usr/bin/env bash\n'
                    'case "$(basename "$0")" in\n'
                    '  helm) exit 1 ;;\n'
                    '  gh) echo fake-token ;;\n'
                    '  openssl) echo fake-passphrase ;;\n'
                    '  flux) printf "%s\\n" "$*" >>"$FLUX_LOG" ;;\n'
                    'esac\n'
                )
                mock.chmod(0o755)
                for tool in ("docker", "kubectl", "helm", "tofu", "gh", "jq", "openssl", "python3", "git", "flux"):
                    shutil.copy(mock, root / tool)
                key_file = root / "app.pem"
                key_file.write_text("test-key")
                env = {
                    **os.environ,
                    "PATH": f"{root}:{os.environ['PATH']}",
                    "FLOOR_CONFIG_REPO": "https://github.com/osinfra-io/factory",
                    "FLOOR_CONFIG_REF": "feature/test",
                    "FLOOR_GITHUB_APP_SECRET": "" if scenario in ("public", "create", "incomplete") else "flux-app",
                    "FLOOR_GITHUB_APP_CLIENT_ID": "client-id" if scenario in ("create", "incomplete") else "",
                    "FLOOR_GITHUB_APP_INSTALLATION_OWNER": "osinfra-io" if scenario == "create" else "",
                    "FLOOR_GITHUB_APP_PRIVATE_KEY_FILE": str(key_file) if scenario == "create" else "",
                    "FLUX_LOG": str(root / "flux-commands"),
                    "SCENARIO": scenario,
                    "STAGE_LOG": str(root / "stages"),
                    "TF_VAR_flux_github_app_secret_name": "stale-value",
                }
                run = subprocess.run(
                    ["bash", str(floor / "setup.sh")],
                    env=env, text=True, capture_output=True, check=False,
                )
                if scenario == "missing":
                    self.assertIn("GitHub App secret flux-app is missing", run.stderr)
                    self.assertFalse((root / "stages").exists())
                elif scenario == "incomplete":
                    self.assertIn("set all of FLOOR_GITHUB_APP_CLIENT_ID", run.stderr)
                    self.assertFalse((root / "stages").exists())
                else:
                    self.assertEqual(run.returncode, 42, run.stderr)
                    stages = (root / "stages").read_text()
                    secret = {"public": "", "app": "flux-app", "create": "flux-github-app"}[scenario]
                    self.assertIn(
                        f"engine apply -auto-approve -input=false -target=module.flux_operator"
                        f"|https://github.com/osinfra-io/factory|refs/heads/feature/test|{secret}",
                        stages,
                    )
                    if scenario == "create":
                        command = (root / "flux-commands").read_text()
                        self.assertIn("create secret githubapp flux-github-app", command)
                        self.assertIn("--app-client-id=client-id", command)
                        self.assertIn(f"--app-private-key={key_file}", command)
                    else:
                        self.assertFalse((root / "flux-commands").exists())


if __name__ == "__main__":
    unittest.main()
