# Instructions for AI agents

LimitBell is a Mac menu bar app. `README.md` is the guide for users and developers. This repository is **public**.

## Every push is also a release

People get the app from the [releases page](https://github.com/krishnabrchand/limit-bell/releases/latest). A push alone updates only the code there, not the app.

1. Push only when the user asks for it.
2. **With every push, also publish a new release with a new build. Do not ask about it:** the request to push is the permission for both. This is also true if only texts or pictures have changed.
3. The app is published as a **DMG**, never as a zip.
4. If a test or a check below fails, do not push and do not publish. Tell the user what is wrong.
5. Afterwards, tell the user the new version, what is in it, and the link.

## Push and publish: the steps

1. **Version.** Compare with `gh release list`. Texts and small fixes: 1.0 to 1.0.1. New features: 1.0 to 1.1. Change `MARKETING_VERSION` and raise `CURRENT_PROJECT_VERSION` by one, each in both places in `LimitBell.xcodeproj/project.pbxproj`. Change the version in "Make the DMG" in `README.md` too. Never use a version or tag twice, and never replace the file of a published release.
2. **Test.** All tests must pass:

   ```bash
   xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -derivedDataPath build/Tests test
   ```

3. **Commit**, but do not push yet. `git status` must be clean, so that the build is exactly this commit.
4. **Build** for Apple silicon and Intel:

   ```bash
   xcodebuild -project LimitBell.xcodeproj -scheme LimitBell -configuration Release -derivedDataPath build/Release ONLY_ACTIVE_ARCH=NO build
   ```

5. **Make the DMG.** It has the app and a shortcut to Applications. The name must be `LimitBell.dmg`, because links use it. `mktemp` gives a new, empty folder each time:

   ```bash
   folder=$(mktemp -d) && ditto --norsrc --noextattr build/Release/Build/Products/Release/LimitBell.app "$folder/LimitBell.app" && ln -s /Applications "$folder/Applications" && hdiutil create -volname LimitBell -srcfolder "$folder" -fs HFS+ -format UDZO -ov build/LimitBell.dmg
   ```

6. **Check the DMG.** `hdiutil verify` passes. Open it with `hdiutil attach -nobrowse -readonly -mountpoint <empty folder>`, check the app inside, and close it with `hdiutil detach`:
   - `codesign --verify --deep --strict` passes.
   - `lipo -archs` shows `x86_64 arm64` for both programs in `Contents/MacOS`.
   - The version in `Contents/Info.plist` is the new one.
   - No personal data: search all files of the app for the user's name, company and home folder.
7. **Push**, and check that GitHub has the same commit.
8. **Publish**, with short notes in plain words: what is new, how to install, and that settings and alarms stay.

   ```bash
   gh release create v<version> build/LimitBell.dmg --target "$(git rev-parse HEAD)" --title "LimitBell <version>" --notes-file <file>
   ```

9. **Check the result.** Download `https://github.com/krishnabrchand/limit-bell/releases/latest/download/LimitBell.dmg` and compare its `shasum -a 256` with your DMG.
10. Offer to install the same build in Applications, if it is not there yet.

## Always

- **No personal data** in code, tests, pictures, commit messages or release notes: no names, email addresses, company names or paths with a user name. Use sample names such as "Work" and "Private".
- Commit messages, pull requests and release notes do not mention AI tools as authors, and have no "Co-Authored-By" or "Generated with" lines.
- Install in `/Applications` only when the user asks. Quit LimitBell first, but not while an alarm rings, and make a backup of the app and its settings.
- Tests and test copies never use the real settings of LimitBell, `~/.claude` or `~/.codex`.
- Do not change the hook commands in `Core/TaskHooks.swift` without a strong reason. Codex would ask every user to allow them again.
