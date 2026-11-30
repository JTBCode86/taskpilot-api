import json
import sys
from pathlib import Path


PYTHON_39_BASELINE = {
    ("requests", "2.32.5", "PYSEC-2026-2275"),
    ("urllib3", "2.6.3", "PYSEC-2026-141"),
    ("urllib3", "2.6.3", "PYSEC-2026-142"),
    ("urllib3", "2.6.3", "PYSEC-2026-4175"),
    ("urllib3", "2.6.3", "PYSEC-2026-4176"),
    ("urllib3", "2.6.3", "PYSEC-2026-4177"),
}


def report_python(report, result, baseline):
    dependencies = report["dependencies"]
    if not isinstance(dependencies, list) or not dependencies:
        raise ValueError("Python audit did not return dependencies")

    known, new = [], []
    for package in dependencies:
        name, version = package.get("name"), package.get("version")
        if not isinstance(name, str) or not isinstance(version, str):
            raise ValueError("Python audit returned a skipped or invalid dependency")
        vulnerabilities = package["vulns"]
        if not isinstance(vulnerabilities, list):
            raise ValueError("Invalid Python vulnerability list")
        for vulnerability in vulnerabilities:
            identifier = vulnerability["id"]
            if not isinstance(identifier, str) or not identifier:
                raise ValueError("Invalid Python vulnerability identifier")
            finding = (name, version, identifier)
            (known if finding in baseline else new).append(finding)

    if result not in (0, 1) or (result == 1 and not (known or new)):
        raise ValueError(f"pip-audit failed with exit code {result}")
    if result == 0 and (known or new):
        raise ValueError("pip-audit returned findings with a successful exit code")

    for label, findings in (("Known Python 3.9 baseline", known), ("New findings", new)):
        print(f"{label}: {len(findings)}")
        for name, version, identifier in findings:
            print(f"  {name}=={version}: {identifier}")


def report_npm(report, result):
    if report.get("error"):
        raise ValueError(f"npm audit failed: {report['error']}")
    vulnerabilities = report["vulnerabilities"]
    total = report["metadata"]["vulnerabilities"]["total"]
    if not isinstance(vulnerabilities, dict) or type(total) is not int or total != len(vulnerabilities):
        raise ValueError("Invalid npm audit vulnerability report")
    if result not in (0, 1) or (result == 1) != (total > 0):
        raise ValueError(f"npm audit failed with exit code {result}")
    print(json.dumps(report, indent=2))


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in ("python-3.9", "python-3.10", "npm"):
        raise ValueError("Usage: audit_report.py {python-3.9|python-3.10|npm} REPORT EXIT_CODE")
    mode, path, result = sys.argv[1], Path(sys.argv[2]), int(sys.argv[3])
    report = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(report, dict):
        raise ValueError("Audit report must be a JSON object")
    if mode == "npm":
        report_npm(report, result)
    else:
        baseline = PYTHON_39_BASELINE if mode == "python-3.9" else set()
        report_python(report, result, baseline)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Audit report error: {error}", file=sys.stderr)
        sys.exit(1)
