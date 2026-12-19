# K8Secret design

- [`design-system.md`](design-system.md): the spec (principles, tokens, components, wording, accessibility).
- [`implementation-plan.md`](implementation-plan.md): how the SwiftUI app moves to it, step by step.
- [`mockups/`](mockups/index.html): one self-contained HTML file per screen. Open any of them straight from disk. Press **T** to switch light/dark and **P** to switch staging/production.

The mockups are generated. To change them, edit `mockups/src/` and run:

```bash
python3 docs/design/mockups/src/build.py
```
