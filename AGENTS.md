# Instructions for AI agents

LimitBell is a Mac menu bar app. `README.md` is the guide for users and developers. This repository is **public**.

## Every push: ask about a release

People get the app from the [releases page](https://github.com/krishnabrchand/limit-bell/releases/latest). A push updates only the code there, not the app. So a push of new app code should come with a new build.

1. Push only when the user asks for it.
2. **With every push, ask the user: "Also publish a new release with the new build?"** Ask before you push, in the same question if you ask about the push anyway. Never skip the question, and never publish without a yes in this conversation. A yes to an earlier release does not count.
   - Has something in `Core/`, `LimitBell/`, `Settings/` or `LimitBell.xcodeproj/` changed since the last release tag? Then recommend the release, and suggest the version number.
   - Have only texts or pictures changed? Say that the app is the same, and recommend no release.
3. If the answer is yes, do the steps below. If it is no, only push, and tell the user that the download is still the old version.

## Publish a release

1. **Version.** Compare with `gh release list`. Small fixes: 1.0 to 1.0.1. New features: 1.0 to 1.1. Change `MARKETING_VERSION` and raise `CURRENT_PROJECT_VERSION` by one, each in both places in `LimitBell.xcodeproj/project.pbxproj`. Change the version in "Make the zip" in `README.md`. Never use a version or tag twice, and never replace the file of a published release.
2. **Test.** All tests must pass. Do not publish if one fails.

   ```bash
   xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -derivedDataPath build/Tests test
   ```

3. **Commit and push**, so that the tag names exactly the code of the build. `git status` must be clean.
4. **Build** for Apple silicon and Intel:

   ```bash
   xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -configuration Release -derivedDataPath build/Release ONLY_ACTIVE_ARCH=NO build
   ```

5. **Zip.** The name must be `LimitBell.zip`, because links use it.

   ```bash
   ditto -c -k --norsrc --noextattr --keepParent build/Release/Build/Products/Release/LimitBell.app build/LimitBell.zip
   ```

6. **Check** the unpacked zip in a new folder:
   - `codesign --verify --deep --strict` passes.
   - `lipo -archs` shows `x86_64 arm64` for both programs in `Contents/MacOS`.
   - The version in `Contents/Info.plist` is the new one.
   - No personal data: search all files of the app for the user's name, company and home folder.
7. **Publish**, with short notes in plain words: what is new, how to install, and that settings and alarms stay.

   ```bash
   gh release create v<version> build/LimitBell.zip --target "$(git rev-parse HEAD)" --title "LimitBell <version>" --notes-file <file>
   ```

8. **Check the result.** Download `https://github.com/krishnabrchand/limit-bell/releases/latest/download/LimitBell.zip` and compare its `shasum -a 256` with your zip.
9. Tell the user the link and the version. Offer to install the same build in Applications, if it is not there yet.

## Always

- **No personal data** in code, tests, pictures, commit messages or release notes: no names, email addresses, company names or paths with a user name. Use sample names such as "Work" and "Private".
- Commit messages, pull requests and release notes do not mention AI tools as authors, and have no "Co-Authored-By" or "Generated with" lines.
- Install in `/Applications` only when the user asks. Quit LimitBell first, but not while an alarm rings, and make a backup of the app and its settings.
- Tests and test copies never use the real settings of LimitBell, `~/.claude` or `~/.codex`.
- Do not change the hook commands in `Core/TaskHooks.swift` without a strong reason. Codex would ask every user to allow them again.
