# Development

- [Architecture](architecture.md): the repository, the scene and the order things happen in a frame.
- [Tests](tests.md): the Godot tests, what CI runs, probes and benchmarks.
- [CI and releases](ci.md): how Windows and Linux builds and releases are made.
- [Performance](performance.md): the frame-time goal and how it is measured.
- [JSBSim test host](test-host.md): a flight-model host for exercising models and articulations.
- [Roadmap](roadmap.md): what comes next.

This documentation site is built with [MkDocs Material](https://squidfunk.github.io/mkdocs-material/) from `docs/`
and `mkdocs.yml`, and published to GitHub Pages by `.github/workflows/docs.yml` on every push to `main` that changes
it. To preview it locally:

```bash
pip install "mkdocs-material>=9.5,<10"
mkdocs serve          # http://127.0.0.1:8000
```
