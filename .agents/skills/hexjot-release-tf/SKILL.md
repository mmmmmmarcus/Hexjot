---
name: hexjot-release-tf
description: Hexjot-release-tf 双端发布。用于 Hexjot 发版、发 TF、续发及状态检查。完整发布执行 Git 推送、CloudKit 生产更新、iOS TestFlight 分发、Mac Developer ID 签名、公证、DMG 打包和 GitHub Release。
---

# Hexjot-release-tf

在 Hexjot 项目中，调用本技能执行“发布”“发 TF”或“发布 TestFlight”时，默认同时交付 iOS / iPadOS 内部 TestFlight 和 Mac GitHub Release。两项均为完整发布的必做步骤。用户明确指定仅处理某端或某一步时按其范围执行。先判断用户要完整发布、仅预检、续传、查状态还是特定步骤。遵循本次授权范围。仅查询或演练时不提交、推送、部署或上传。续发时分别核对 Apple 和 GitHub，复用已有成功结果，继续未完成的一端。

在 Hexjot 仓库根目录运行。以下 `S` 指本技能目录，安装位置变化时使用实际路径。只在本地使用已登录的 Xcode、Git 和 CloudKit 账号。不要把凭证、原始日志、签名材料或笔记数据放进仓库或报告。

## 1. 确认版本和发布内容

```bash
S="${CODEX_HOME:-$HOME/.codex}/skills/hexjot-release-tf"
"$S/scripts/ios.sh" check
git diff --stat
git diff --cached --stat
git ls-remote --symref origin HEAD
```

- 核对 GitHub `mmmmmmarcus/Hexjot`、当前分支、上游和发布目标。通常为 `origin/main`。检查已暂存、未暂存和新增文件。留意未跟踪的 Swift、图标、中文资源、entitlements 和工程引用。分开无关改动，必要时在隔离目录准备发布，不清空用户工作区。
- 发布前用 `gh release list --limit 20`、`git ls-remote --tags origin` 和 `gh release view "v$V"` 对照项目版本、远端标签、草稿、已发布附件和对应提交。先从 project.yml 读取 V。已有同一发行的标签和资产时转入校验。新发行若版本已占用且未指定版本，按最新正式版递增补丁版本，保持两端 MARKETING_VERSION 一致。若用户指定的版本与既有发行冲突，先核实意图，不覆盖既有标签或附件。查询失败时先排查访问权限和网络。
- 在提交前更新 `project.yml` 中的版本，核对 Mac 的 CURRENT_PROJECT_VERSION，并根据实际变更准备非空 `docs/releases/$V.md`。检查 GitHub 发布权限、Developer ID Application 身份、Xcode 团队和 notarytool 钥匙串配置。默认配置名为 `spotter-notary`，可通过 `NOTARY_KEYCHAIN_PROFILE` 指定。
- 从 `project.yml` 和 Release 构建设置核对 MARKETING_VERSION。打开 [Hexjot iOS 构建列表](https://appstoreconnect.apple.com/apps/6850652286/testflight/ios)，核对团队 Q9MD524YL5 和 Bundle ID com.marcusfei.hexjot.ios。先查 Build Uploads、已分发版本、Xcode Organizer、旧目录 `build/testflight/internal-*/` 和新目录 `build/testflight/$V-$B/`。比对 archive.log、upload.log、归档 Info.plist 与可用的 commit 或 source.sha256，核实在途包是否已包含本次改动。不能仅凭构建号推断源码。脚本的重复上传保护只覆盖当前目录。已被 Apple 接收的同一发布只续查，不因等待而换号重传。确实需要新包时选未使用的递增整数作为 B。V 表示营销版本。脚本通过 CURRENT_PROJECT_VERSION 覆盖 iOS 构建号，避免连带改动 Mac。记录 V、B 和本次变更摘要。
- 确认目标为内部测试组 Internal Auto 或用户指定的组。若要求外部测试，另用允许外测的导出配置，核对外部组、测试信息和 Beta Review 状态。随附 Internal.plist 只用于内部测试。

## 2. 测试并推送

1. 若源文件、资源或配置变化，运行 `xcodegen generate` 并审查工程差异。运行 `bash Tools/test.sh`。按变更做模拟器冒烟测试，涉及首次引导时用独立数据验证跳过同步、进入编辑器和重启。生产数据不要用于破坏性测试。完整发布始终验证 Mac 和 iOS 两端构建。
2. 用 `git add -- <明确路径>` 或分块暂存，复核 `git diff --cached` 和 `git diff --cached --check` 后提交。排除 build、签名文件、私密配置和无关改动。已提交的同一内容直接复用。
3. `git fetch origin` 后检查分叉。无冲突且目标已确认时运行 `git push origin "HEAD:refs/heads/$branch"`，branch 为确认的当前发布分支。用 `git ls-remote origin "refs/heads/$branch"` 与 `git rev-parse HEAD` 比对。遵守受保护分支的 PR 和 CI 流程，不强推。若以合并结果发布，切到合并后的提交复查测试。记录最终 SHA 和远端链接。

## 3. 更新服务端

当前同步后端为 CloudKit 私有数据库。每次检查仓库是否新增独立服务和部署配置。若有，按该服务现有发布脚本部署对应提交，核对线上版本、健康检查及兼容性。没有独立服务时只处理 CloudKit。

- 按 `Shared/NoteCloudRecord.swift`、`Shared/NoteCloudSyncManager.swift` 和两端 entitlements 复核 `iCloud.com.marcusfei.hexjot`、Notes zone、Note 类型、字段类型、加密、索引及权限。重点检查 images 资产列表、加密 imageIDs 和删除记录。评估旧客户端覆盖附件的风险，必要时协调兼容版本。
- 在 [CloudKit Console](https://icloud.developer.apple.com/dashboard/) 对照 Development 与 Production。也可对每个环境执行 `xcrun cktool export-schema --team-id Q9MD524YL5 --container-id iCloud.com.marcusfei.hexjot --environment "$env" --output-file "$tmp/$env.ckdb"`，env 取 development 和 production，tmp 为新建临时目录。缺少管理令牌时使用已登录的 Console。
- 已满足需求则记录无需变更。缺字段时先在 Development 准备并验证兼容的增量变更，检查 Deploy Schema Changes 全部差异，仅部署本次获授权的内容，然后重新读取 Production 核实。不能夹带无关变更、重置环境或删除用户记录。生产不兼容时先解决再上传。明确区分 schema 核验与真实设备间同步测试。

## 4. iOS 签名、归档、上传

设置已核实的 V 和 B。使用当前发行提交，保持工作区干净。分开执行以下操作，归档通过后再上传。上传后立即推进第 5 节，Apple 处理期间继续完成 Mac 交付。任一端遇到阻塞，继续处理另一端可独立完成的步骤。

```bash
"$S/scripts/ios.sh" archive "$V" "$B"
```

脚本核对本地及远端 SHA，运行 HexjotMobile Release 真机归档，检查签名、包名、版本、团队、CloudKit Production 和推送权限。产物、提交号和日志位于 `build/testflight/$V-$B/`。可单独执行 `"$S/scripts/ios.sh" verify "$V" "$B" "$archive"` 检查已有 xcarchive。检查本次关键功能与资源已打包，并核实加密合规声明与实际功能一致。

```bash
"$S/scripts/ios.sh" upload "$V" "$B"
```

上传会自动完成分发签名，校验提交与二进制并记录尝试。若 Xcode 提示某账号缺少 Token，先看最终退出状态及 Apple 记录。确认认证失败时检查正确团队的 Xcode Accounts、钥匙串和分发证书，可用 Organizer 打开同一归档选择 Distribute App → TestFlight Internal Only。需要登录时由用户完成认证。不要索取密码。

- 发现超时、失败或已有 upload-attempt 时先检查 Apple 对应记录。已上传或 Processing 时只跟踪，避免重复上传。确认未被接受且故障已修复后，将旧 upload-attempt、export、upload.log 移到该次目录内带时间戳的备份，再用同一归档重试一次。重复失败报告具体原因。已占用构建号且须重打包时用新号。
- Apple 处理完成后，核对目标组是否包含该构建。未自动分配则在已授权的目标组添加并复核。查看 TestFlight 客户端的版本与安装或更新按钮，或核对对应版本的可测试通知。仅有 Upload succeeded 或 Processing 时明确标注待处理。持续跟踪正常处理，长时间没有变化时给出带时间的状态和后台链接，保留后续查验入口。

## 5. Mac 签名、公证、DMG 和 GitHub Release

使用与 iOS 一致的已推送提交。复核 `sha=$(git rev-parse HEAD)`、远端分支和干净工作区。检查 `Tools/release-mac.sh` 的当前行为。已有同一提交且可验证的产物时从对应阶段继续。首次打包前将已有 build/release 目录移到唯一的备份路径，脚本会清理该目录。

在 Bash 中逐段执行，失败时先解决对应问题。使用 --no-publish 将打包与公开发布分开，完成验证后必须继续执行 GitHub 发布步骤。

```bash
set -euo pipefail
bash Tools/release-mac.sh --no-publish
app=build/release/export/Hexjot.app
dmg="build/release/Hexjot-$V.dmg"
test "$(git rev-parse HEAD)" = "$sha"
test -z "$(git status --porcelain)"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "$V"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$dmg"
xcrun stapler validate "$app"
xcrun stapler validate "$dmg"
spctl --assess --type execute -v "$app"
spctl --assess --type open --context context:primary-signature -v "$dmg"
shasum -a 256 "$dmg"
```

确认 App 和 DMG 均使用正确团队的 Developer ID 签名、通过公证并装订票据。检查 App 的 Hardened Runtime、CloudKit Production 和容器权限。脚本会重新生成工程，若出现跟踪文件差异，先审查、修正提交和重新构建，确保双端来源一致。

再次核对远端标签及 Release。若标签已存在，验证其解析出的提交等于 sha，包括带注释标签。不同则停止该标签的发布。同一版本还没有 Release 时执行下列创建命令。若已有本次发行的草稿或缺少附件，核实归属后仅补齐缺项并完成发布，不重复创建，不用 --clobber。

```bash
gh release create "v$V" "$dmg" --target "$sha" --title "Hexjot $V" --notes-file "docs/releases/$V.md"
```

所有发布路径都需复核远端标签指向、Release 已公开且非草稿、附件名称和下载内容。新建和续发均需验证。

```bash
gh release view "v$V" --json url,tagName,isDraft,isPrerelease,assets
git ls-remote --tags origin "refs/tags/v$V" "refs/tags/v$V^{}"
download=$(mktemp -d)
gh release download "v$V" --pattern "Hexjot-$V.dmg" --dir "$download"
cmp "$dmg" "$download/Hexjot-$V.dmg"
```

续发时若本地原件缺失，核对远端资产摘要与已记录的发布摘要，并对下载件复查签名、公证和 Gatekeeper。缺少可核验的原始摘要时如实注明。

## 6. App Store 送审

仅在用户要求上架或提交审核时执行。iPhone、iPad 和 Mac 共用一条 App 记录（Apple ID 6850652286，通用购买），Mac App Store 版因此与 iOS 同为 com.marcusfei.hexjot.ios。它由目标 HexjotAppStore 构建，启用 App Sandbox，不含 GitHub 更新检查，与 Developer ID 的 DMG 版（com.marcusfei.hexjot）是两个独立的 App，DMG 渠道照常发布。

- 内部 TestFlight 构建不能送审。用 `HEXJOT_EXPORT=AppStore "$S/scripts/ios.sh" upload "$V" "$B"` 上传可送审的 iOS 构建，用 `"$S/scripts/mac-appstore.sh" archive "$V" "$B"` 和 `upload` 处理 Mac。两端构建号按平台各自递增，版本号须与后台版本页一致。Mac 归档不能在 `umask 077` 下生成，Apple 会拒收仅所有者可读的安装包。
- 上传前在本机运行一次归档内的沙盒版 Hexjot.app，确认能启动、窗口出现且日志里没有与功能相关的 sandbox deny。它会以新设备身份接入 iCloud，不要在启用同步的实例里写入演示数据。
- 商店截图用演示数据拍摄：iPhone 6.9 英寸 1320×2868、iPad 13 英寸 2064×2752、Mac 2880×1800。拍 Mac 截图时不启动同步，六页笔记的 ID 在所有设备上相同，带同步的演示数据会覆盖真实笔记。
- 隐私政策和支持页面在 main 分支的 docs 目录（https://mmmmmmarcus.github.io/Hexjot/），App 内设置页有隐私政策入口。功能涉及权限或联网的变化时同步更新页面、审核备注和隐私标签。当前隐私标签为“未收集数据”。
- 在 App Store Connect 核对两个平台的版本页：描述、关键词、截图、构建、审核联系人和备注、年龄分级、分类、价格与销售范围。中国大陆需要 App 备案号，欧盟 27 国需要先声明 DSA 经营者身份，未具备时如实报告这些地区未上架。
- 每个平台各建一个审核提交。提交前列出仍缺的必填项，提交后记录提交 ID、状态和后台链接。操作完成后保留 App Store Connect 登录状态。

## 7. 双端交付报告

给出远端提交链接和 SHA、服务端更新或无需变更的依据、测试结果、iOS 版本与构建号、Apple 状态、测试组及可安装证据。另列 Mac 版本、签名和公证结果、Gatekeeper、DMG SHA-256、GitHub Release 与直接下载链接、回下载验证结果。任一端仍在处理或失败时分开标明状态、阻塞原因和续发位置。仅在两端都已验证后报告完整发布成功。
