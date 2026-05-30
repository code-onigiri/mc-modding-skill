# CI・リリース・バージョン管理

## バージョン命名規則

Minecraft Modでは以下の形式が一般的：

```
{mod_version}+{mc_version}
```

例：`1.2.3+1.21.1`

- `mod_version` — SemVer（1.2.3 など）
- `mc_version` — 対応Minecraftバージョン

## GitHub Actions（GitHub Releases）

`.github/workflows/build.yml`：

```yaml
name: Build
on: [push, pull_request]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          java-version: '21'
          distribution: 'temurin'
      - name: Setup Gradle
        uses: gradle/actions/setup-gradle@v3
      - name: Build
        run: ./gradlew build
      - name: Upload Artifact
        uses: actions/upload-artifact@v4
        with:
          name: mod-jar
          path: build/libs/*.jar
```

`.github/workflows/release.yml`（tag push時）：

```yaml
name: Release
on:
  push:
    tags:
      - 'v*'
jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          java-version: '21'
          distribution: 'temurin'
      - name: Build
        run: ./gradlew build
      - name: Create GitHub Release
        uses: softprops/action-gh-release@v1
        with:
          files: build/libs/!(*-dev.jar | *-sources.jar)
```

## Modrinth / CurseForge への自動公開

### build.gradle

```groovy
plugins {
    id 'net.neoforged.moddev' version '2.0.x'
    id 'com.modrinth.minotaur' version '2.+'
    id 'net.darkhax.curseforgegradle' version '1.1.+'
}

modrinth {
    token = System.getenv("MODRINTH_TOKEN")
    projectId = "your-project-id"
    versionNumber = "${mod_version}+${minecraft_version}"
    versionType = "release"
    uploadFile = jar
    gameVersions = ["${minecraft_version}"]
    loaders = ["neoforge"]
    changelog = file("CHANGELOG.md").text
}

curseforge {
    apiKey = System.getenv("CURSEFORGE_TOKEN")
    project {
        id = 123456
        changelog = file("CHANGELOG.md")
        releaseType = "release"
        addGameVersion "Minecraft 1.21:1.21.1"
        addGameVersion "NeoForge"
        mainArtifact(jar) {
            displayName = "${mod_name} ${mod_version}"
        }
    }
}
```

### GitHub Actions Secrets

`MODRINTH_TOKEN` と `CURSEFORGE_TOKEN` を GitHub Repository → Settings → Secrets → Actions に設定する。

## CHANGELOG.md

リリース毎に変更内容を記録する。以下の形式が一般的：

```markdown
## [1.2.3] - 2024-01-15
### Added
- 新しいブロックXを追加
### Fixed
- BlockEntityの同期バグを修正
### Changed
- レシピの材料を鉄インゴットから金インゴットに変更
```

## よくある間違い

- GitHub Actions の `actions/upload-artifact` で `-dev.jar` や `-sources.jar` もアップロードしないように `!` パターンで除外する。
- `mods.toml` / `neoforge.mods.toml` の `version` が `${mod_version}` に正しく展開されているか確認する。
- Modrinth/CurseForge への自動公開では、APIキーをGitHub Secretsに入れ、Workflow内で `System.getenv(...)` で読む。決してリポジトリに直接キーを書かない。
