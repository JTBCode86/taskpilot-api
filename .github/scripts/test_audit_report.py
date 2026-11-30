import contextlib
import io
import unittest

from audit_report import PYTHON_39_BASELINE, report_npm, report_python


class AuditReportTests(unittest.TestCase):
    def test_python_distinguishes_known_findings_from_new(self):
        report = {"dependencies": [
            {"name": "urllib3", "version": "2.6.3", "vulns": [
                {"id": "PYSEC-2026-141"}, {"id": "PYSEC-NEW"}
            ]},
            {"name": "urllib3", "version": "2.8.0", "vulns": [
                {"id": "PYSEC-2026-141"}
            ]},
        ]}
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            report_python(report, 1, PYTHON_39_BASELINE)
        self.assertIn("Known Python 3.9 baseline: 1", output.getvalue())
        self.assertIn("New findings: 2", output.getvalue())

    def test_python_rejects_errors_and_skipped_dependencies(self):
        with self.assertRaises(ValueError):
            report_python({"dependencies": [{"name": "requests", "version": "1", "vulns": []}]}, 1, set())
        with self.assertRaises(ValueError):
            report_python({"dependencies": [{"name": "requests", "skip_reason": "not audited"}]}, 1, set())
        with self.assertRaises(ValueError):
            report_python({"dependencies": []}, 0, set())
        with self.assertRaises(ValueError):
            report_python({"dependencies": [{"name": "requests", "version": "1", "vulns": [{"id": "X"}]}]}, 0, set())

    def test_python_baseline_is_not_applied_to_other_versions(self):
        report = {"dependencies": [
            {"name": "requests", "version": "2.32.5", "vulns": [{"id": "PYSEC-2026-2275"}]}
        ]}
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            report_python(report, 1, set())
        self.assertIn("Known Python 3.9 baseline: 0", output.getvalue())
        self.assertIn("New findings: 1", output.getvalue())

    def test_npm_findings_are_informative(self):
        report = {"vulnerabilities": {"example": {"severity": "high"}},
                  "metadata": {"vulnerabilities": {"total": 1}}}
        with contextlib.redirect_stdout(io.StringIO()):
            report_npm(report, 1)

    def test_npm_rejects_errors_and_invalid_reports(self):
        with self.assertRaises(ValueError):
            report_npm({"error": {"code": "EAUDIT"}}, 1)
        with self.assertRaises(ValueError):
            report_npm({"vulnerabilities": {}, "metadata": {"vulnerabilities": {"total": 0}}}, 1)
        with self.assertRaises(ValueError):
            report_npm({"vulnerabilities": {}, "metadata": {"vulnerabilities": {"total": 1}}}, 0)
        with self.assertRaises(ValueError):
            report_npm({"vulnerabilities": {"example": {}}, "metadata": {"vulnerabilities": {"total": 1}}}, 0)


if __name__ == "__main__":
    unittest.main()
