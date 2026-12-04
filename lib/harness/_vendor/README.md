# Vendored dependencies

The engine is stdlib-only. The single vendored package is used only when the standard
library lacks it.

| package | version | license | used when | source |
|---|---|---|---|---|
| `tomli/` | 2.2.1 | MIT (`tomli/LICENSE`) | python < 3.11 (no `tomllib`) | https://pypi.org/project/tomli/2.2.1/ (sdist `src/tomli/`, unmodified) |

`tomli-<version>.dist-info/METADATA` declares the copy so the release SBOM (syft) lists it.

Update: download the sdist, copy `src/tomli/*.py` and `LICENSE` here unchanged, rename the
`dist-info` directory and bump its `Version:`, bump the table above, run `harness test unit`
(`tests/unit/test_deps.py` keeps the three versions in step).
