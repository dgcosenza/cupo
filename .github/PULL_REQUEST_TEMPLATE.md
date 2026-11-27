## Summary

<!-- What changes, and why. One or two sentences are enough. -->

## Kind of change

- [ ] Bug fix
- [ ] New feature or changed behaviour
- [ ] Provider definition or conformance cases (`providers/`)
- [ ] Documentation only
- [ ] Build, CI or repository files

## Checklist

- [ ] **Tests.** A change in behaviour comes with tests in the matching test target. `Scripts/test.sh` passes for the macOS app.
- [ ] **No secrets.** The diff, the tests, the fixtures and this description contain no key, token, password, e-mail address, account identifier or path from a real account. Example values are invented.
- [ ] **Definitions follow the format.** Each definition follows `providers/SCHEMA.md`, has a `documentation` link to the vendor's own page, has `"status": "experimental"` unless a real-account check is recorded, and has conformance cases in `providers/conformance/<id>/` for the typical reading and the failure cases.
- [ ] **Professional English.** Interface text, messages, documentation, comments and commit messages are in professional technical English.
- [ ] **Documentation.** README.md, `docs/` and CHANGELOG.md are updated where a user can see the change.
- [ ] **Definition of done.** Section 5 of `docs/CONTRIBUTING.md` is complete.
