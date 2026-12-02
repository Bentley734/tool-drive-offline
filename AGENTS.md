# iTool releases

The maintainer has authorized publishing completed iTool releases to GitHub without a separate request. Honor an explicit request to keep work local or delay publication. Keep changes under review on a branch until they are ready to ship.

When the changes are ready for release, advance `macOS App/VERSION`, both Windows assembly versions, and both Apple Xcode project versions and build numbers. Add release notes in `docs/releases/<version>.md`. Run the relevant local tests and open a pull request. Merge after the Windows checks pass, then monitor **Publish iTool release** until GitHub marks the release latest. The workflow starts when the version file changes on `main`.

The workflow builds and tests Mac and Windows, packages unsigned iOS and tvOS device builds, and verifies uploaded asset digests while the release is a draft. Use the stable release asset names and keep app identifiers, updater compatibility, and user data paths intact.

If a run fails, fix the cause and rerun **Publish iTool release** from `main`. A same-version draft can resume with its original checked artifacts. A draft for a different commit or with different assets must be handled explicitly. Preserve already published releases.
