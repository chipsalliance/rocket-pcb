## Summary

<!-- Describe what changed and why. For design changes, include before and after schematic or PCB views where useful. -->

## Verification

<!-- List the checks you ran, their results, remaining violations and any tests still needed. -->

## Review checklist

<!-- Remove items that do not apply. -->

- [ ] I updated the affected README files and board images.
- [ ] The design follows the project's KiCad 10, CHIPSAlliance template and CMake conventions.
- [ ] I reused shared parts or added new parts to `rocket-pcblib` following KLC. The board references a published library commit.
- [ ] I ran the applicable ERC, DRC, production and PDF targets and reported the results above.
- [ ] Mechanical sources are in `<board>/mechanical/<assembly>/`. Generated exports stay in `<board>/build/mechanical/`.
- [ ] I excluded build outputs, review reports and temporary scripts.
- [ ] I preserved design credit and used `<scope>: <change>` and `git commit -sS` for my commits.
