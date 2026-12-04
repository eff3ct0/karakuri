# <project>

<Project purpose in one sentence.>

## Related repos

- Depends on: `eff3ct0/assay` provides the devenv module through the `assay` input.
- Used by: none.

## Run

`devenv shell -- <cmd>`

## Test

`devenv test` runs every check, as in CI. While working, use `devenv shell -- assay check [--fast] [<check>...]` to select checks and `devenv shell -- assay findings` for the analyzer's findings on the change.
