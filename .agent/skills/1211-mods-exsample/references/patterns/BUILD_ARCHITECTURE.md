# ビルドアーキテクチャ — 非自明な設計パターン

## 概要

大規模Modのビルド構成は単一source setを超える。マルチローダー対応・サブモジュール分割・ServiceLoaderによるプラットフォーム抽象など、ビルドそのものが設計パターンになる。

## 1. 標準 Single-Project build.gradle (Forge 1.20.1)

```groovy
plugins {
    id 'eclipse'
    id 'idea'
    id 'maven-publish'
    id 'net.minecraftforge.gradle' version '[6.0,6.2)'
    id 'org.spongepowered.mixin' version '0.7.+'
}

version = mod_version
group = mod_group_id

base {
    archivesName = mod_id
}

java.toolchain.languageVersion = JavaLanguageVersion.of(17)

minecraft {
    mappings channel: 'official', version: minecraft_version

    accessTransformer = file('src/main/resources/META-INF/accesstransformer.cfg')

    runs {
        client {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            property 'forge.enabledGameTestNamespaces', mod_id
            mods {
                "${mod_id}" {
                    source sourceSets.main
                }
            }
        }
        server {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            property 'forge.enabledGameTestNamespaces', mod_id
            mods {
                "${mod_id}" {
                    source sourceSets.main
                }
            }
        }
        gameTestServer {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            property 'forge.enabledGameTestNamespaces', mod_id
            mods {
                "${mod_id}" {
                    source sourceSets.main
                }
            }
        }
        data {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            args '--mod', mod_id, '--all', '--output', file('src/generated/resources/'), '--existing', file('src/main/resources/')
            mods {
                "${mod_id}" {
                    source sourceSets.main
                }
            }
        }
    }
}

sourceSets.main.resources { srcDir 'src/generated/resources' }

repositories {
    maven {
        url 'https://cursemaven.com'
        content { includeGroup 'curse.maven' }
    }
    maven {
        url 'https://modmaven.dev'
    }
}

dependencies {
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"

    compileOnly fg.deobf("mezz.jei:jei-${minecraft_version}-common-api:${jei_version}")
    compileOnly fg.deobf("mezz.jei:jei-${minecraft_version}-forge-api:${jei_version}")
    runtimeOnly fg.deobf("mezz.jei:jei-${minecraft_version}-forge:${jei_version}")

    annotationProcessor 'org.spongepowered:mixin:0.8.5:processor'
}

jar {
    manifest {
        attributes([
            'Specification-Title'     : mod_id,
            'Specification-Vendor'    : mod_authors,
            'Specification-Version'   : '1',
            'Implementation-Title'    : project.name,
            'Implementation-Version'  : project.jar.archiveVersion,
            'Implementation-Vendor'   : mod_authors,
            'Implementation-Timestamp': new Date().format('yyyy-MM-dd\'T\'HH:mm:ssZ'),
            'MixinConfigs'            : "${mod_id}.mixins.json"
        ])
    }
}

publishing {
    publications {
        mavenJava(MavenPublication) {
            artifact jar
        }
    }
    repositories {
        maven {
            url 'file://${project.projectDir}/mcmodsrepo'
        }
    }
}
```

## 2. Multi-SourceSet build.gradle (GregTech / Mekanism スタイル)

```groovy
plugins {
    id 'net.minecraftforge.gradle' version '[6.0,6.2)'
    id 'org.spongepowered.mixin' version '0.7.+'
    id 'com.github.johnrengelman.shadow' version '8.1.1'
}

sourceSets {
    api
    core
    common
}

configurations {
    apiCompileClasspath.extendsFrom(compileClasspath)
    coreCompileClasspath.extendsFrom(compileClasspath)
    commonCompileClasspath.extendsFrom(compileClasspath)
}

dependencies {
    apiImplementation sourceSets.main.output
    coreImplementation sourceSets.main.output
    commonImplementation sourceSets.main.output

    coreImplementation sourceSets.api.output
    commonImplementation sourceSets.core.output
}

tasks.named('compileApiJava') {
    sourceCompatibility = targetCompatibility = JavaVersion.VERSION_17
}

tasks.named('compileCoreJava') {
    sourceCompatibility = targetCompatibility = JavaVersion.VERSION_17
}

tasks.named('compileCommonJava') {
    sourceCompatibility = targetCompatibility = JavaVersion.VERSION_17
}

java {
    registerFeature('api') {
        usingSourceSet(sourceSets.api)
    }
}

shadowJar {
    archiveClassifier = 'shadow'
    configurations = [project.configurations.shadow]
    relocate 'com.example.lib', "${mod_id}.relocated.lib"
    exclude 'META-INF/maven/**'
    exclude 'META-INF/*.SF'
    exclude 'META-INF/*.DSA'
    exclude 'META-INF/*.RSA'
}

reobf {
    shadowJar {}
}

tasks.build.dependsOn shadowJar
tasks.shadowJar.finalizedBy 'reobfShadowJar'
```

## 3. Xplat/Forge/Fabric Multi-Project (Architectury)

For cross-loader support, use the Architectury Loom pattern. `settings.gradle` includes `:common`, `:forge`, `:fabric` subprojects. Root `build.gradle` applies `dev.architectury.loom` to all subprojects with shared Minecraft + Mojmap dependencies. `common/` holds shared code; `forge/` and `fabric/` add platform-specific dependencies and shadow configurations. See [Architectury docs](https://docs.architectury.dev/) for the full setup.

## 4. ServiceLoader Setup

Register platform-specific implementations under `META-INF/services/`. Load via `ServiceLoader.load(XplatAbstractions.class)`. Each loader jar includes its own services file. Auto-generation via Gradle task or `@AutoService` is common.

## 5. Annotation Processor Setup

Add `annotationProcessor` dependencies in `build.gradle`. Use `@AutoService` to register processors. Set `options.annotationProcessorGeneratedSourcesDirectory` to route generated output. Common processors: AutoService, Mixin, NeoForge BBM.

## 6. NeoForge 1.21.1 差異

```groovy
plugins {
    id 'java-library'
    id 'net.neoforged.gradle.userdev' version '7.0.+'
    id 'net.neoforged.gradle.mixin' version '7.0.+'
}

version = mod_version
group = mod_group_id
base { archivesName = mod_id }
java.toolchain.languageVersion = JavaLanguageVersion.of(21)

minecraft {
    runs {
        client    { systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id }
        server    { systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id }
        gameTestServer { systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id }
        data {
            programArguments.addAll '--mod', project.mod_id, '--all', '--output', file('src/generated/resources/').absolutePath, '--existing', file('src/main/resources/').absolutePath
        }
    }
}

repositories {
    mavenCentral()
    maven { url 'https://maven.neoforged.net/releases/' }
}

dependencies {
    implementation "net.neoforged:neoforge:${neo_version}"
}

jar {
    manifest {
        attributes([
            'Specification-Title'     : mod_id,
            'Specification-Vendor'    : mod_authors,
            'Specification-Version'   : '1',
            'Implementation-Title'    : project.name,
            'Implementation-Version'  : project.jar.archiveVersion,
            'Implementation-Vendor'   : mod_authors,
            'NeoForge-MixinConfigs'   : "${mod_id}.mixins.json"
        ])
    }
}
```

### ForgeGradle → NeoGradle 変更点

| 項目 | Forge 1.20.1 | NeoForge 1.21.1 |
|------|-------------|-----------------|
| プラグイン | `net.minecraftforge.gradle` | `net.neoforged.gradle.userdev` |
| Minecraft依存 | `minecraft "forge:${version}"` | `implementation "neoforge:${version}"` |
| マッピング | `mappings channel: 'official'` | デフォルトでMojmap（未指定でOK） |
| AT | `accessTransformer` 設定 | `@AccessTransformer` アノテーション推奨 |
| Mixin manifest | `MixinConfigs` | `NeoForge-MixinConfigs` |

## 7. Complete Multi-Module Example

```groovy
// settings.gradle
rootProject.name = 'megamod'
include 'megamod-api'
include 'megamod-core'
include 'megamod-client'
```

```groovy
// megamod-api/build.gradle — pure Java, no MC dependency
plugins { id 'java-library'; id 'maven-publish' }
java { withSourcesJar(); withJavadocJar() }
dependencies { compileOnly "org.jetbrains:annotations:24.1.0" }
publishing {
    publications { mavenJava(MavenPublication) { from components.java; groupId = 'com.example'; artifactId = 'megamod-api' } }
}
```

```groovy
// megamod-core/build.gradle — core implementation
plugins { id 'java-library'; id 'net.minecraftforge.gradle' '[6.0,6.2)' }
dependencies {
    api project(':megamod-api')
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"
}
```

```groovy
// megamod-client/build.gradle — client-only module
plugins { id 'java-library'; id 'net.minecraftforge.gradle' '[6.0,6.2)' }
dependencies {
    api project(':megamod-core')
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"
}
```

### 依存関係グラフ

```
megamod-client ← megamod-core ← megamod-api
                                   ↑  pure Java, published as Maven artifact
```

## 補足: ビルドパターンの選択基準

| 状況 | 推奨パターン |
|------|-------------|
| 単一ローダー・単一jar | 標準 Single-Project (Section 1) |
| 機能別にクラスパス分離 | Multi-SourceSet (Section 2) |
| Forge + Fabric 両対応 | Xplat/Architectury (Section 3) |
| Addon用APIを公開 | Multi-Module + API (Section 7) |
| ローダー抽象を独自に行う | ServiceLoader (Section 4) |
| コード生成でボイラープレート削減 | Annotation Processor (Section 5) |
| NeoForge 1.21+ に移行 | NeoGradle (Section 6) |
