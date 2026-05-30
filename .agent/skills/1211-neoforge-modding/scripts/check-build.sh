#!/usr/bin/env bash
# check-build.sh
# Minecraft Mod プロジェクトのビルド環境を確認し、クリーンビルドを実行する。
# プロジェクトのルートディレクトリから実行すること。

set -euo pipefail

PASS="[PASS]"
FAIL="[FAIL]"
WARN="[WARN]"

echo "=== Minecraft Mod ビルド環境確認 ==="
echo ""

# ── Java 21 ────────────────────────────────────────────────────────────────
echo "Java バージョンを確認中..."
if ! command -v java &>/dev/null; then
    echo "$FAIL java が見つかりません。JDK 21 を https://adoptium.net/ からインストールしてください"
    exit 1
fi

JAVA_VERSION=$(java -version 2>&1 | head -1 | sed -n 's/.*version "\([^"]*\)".*/\1/p')
JAVA_MAJOR=$(echo "$JAVA_VERSION" | cut -d. -f1)

if [[ "$JAVA_MAJOR" -ge 21 ]]; then
    echo "$PASS Java $JAVA_VERSION （JDK 21+ が必要）"
else
    echo "$FAIL Java $JAVA_VERSION — Minecraft 1.21.x には Java 21 が必要です"
    echo "       ダウンロード: https://adoptium.net/en-GB/temurin/releases/?version=21"
    exit 1
fi

# ── Gradle wrapper ──────────────────────────────────────────────────────────
echo ""
echo "Gradle wrapper を確認中..."
if [[ ! -f "gradlew" ]]; then
    echo "$FAIL gradlew が見つかりません。Minecraft Mod プロジェクトのルートにいますか？"
    exit 1
fi
echo "$PASS gradlew を発見"

# ── プラットフォーム検出 ──────────────────────────────────────────────────────
echo ""
echo "Mod プラットフォームを検出中..."

BUILD_FILES=(build.gradle build.gradle.kts settings.gradle settings.gradle.kts gradle.properties)
PLATFORM="unknown"
if grep -qr "architectury" "${BUILD_FILES[@]}" 2>/dev/null; then
    PLATFORM="architectury"
elif grep -qr "net.neoforged" "${BUILD_FILES[@]}" 2>/dev/null; then
    PLATFORM="neoforge"
elif grep -qr "fabric-loom\|fabricmc" "${BUILD_FILES[@]}" 2>/dev/null; then
    PLATFORM="fabric"
fi

echo "$PASS プラットフォーム: $PLATFORM"

# ── 必須ファイル確認 ─────────────────────────────────────────────────────────
echo ""
echo "必須ファイルを確認中..."

case "$PLATFORM" in
  neoforge)
    for f in "src/main/resources/META-INF/neoforge.mods.toml" "gradle.properties"; do
        [[ -f "$f" ]] && echo "$PASS $f" || echo "$WARN $f が見つかりません"
    done
    [[ -f "build.gradle" || -f "build.gradle.kts" ]] && echo "$PASS ビルドスクリプトを発見" || echo "$WARN ビルドスクリプトが見つかりません"
    ;;
  fabric)
    for f in "src/main/resources/fabric.mod.json" "gradle.properties"; do
        [[ -f "$f" ]] && echo "$PASS $f" || echo "$WARN $f が見つかりません"
    done
    [[ -f "build.gradle" || -f "build.gradle.kts" ]] && echo "$PASS ビルドスクリプトを発見" || echo "$WARN ビルドスクリプトが見つかりません"
    ;;
  architectury)
    for f in "common/build.gradle" "common/build.gradle.kts" "fabric/build.gradle" "fabric/build.gradle.kts" "neoforge/build.gradle" "neoforge/build.gradle.kts" "gradle.properties"; do
        [[ -f "$f" ]] && echo "$PASS $f" || echo "$WARN $f が見つかりません"
    done
    ;;
  *)
    echo "$WARN プラットフォームが不明です。ファイルチェックをスキップします"
    ;;
esac

# ── Gradle ビルド実行 ────────────────────────────────────────────────────────
echo ""
echo "./gradlew build を実行中..."
./gradlew build --console=plain

JAR_COUNT=$(find . -type f -path "*/build/libs/*.jar" ! -name "*-sources.jar" ! -name "*-dev.jar" 2>/dev/null | wc -l)
if [[ "$JAR_COUNT" -gt 0 ]]; then
    echo ""
    echo "$PASS ビルド成功！"
    echo "出力 jar:"
    find . -type f -path "*/build/libs/*.jar" ! -name "*-sources.jar" ! -name "*-dev.jar" | while read -r jar; do
        echo "  → $jar"
    done
else
    echo ""
    echo "$FAIL jar が生成されませんでした。上記の Gradle 出力を確認してください"
    exit 1
fi

echo ""
echo "=== ビルド環境の準備が完了しました ==="
