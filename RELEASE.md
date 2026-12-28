# QuotaLens 发布

## 本机测试

执行 `./build.sh --local`。文件名含 `-Local`，采用临时签名，仅作本机测试。请勿把这个文件发给用户。

## 首次配置正式发布

1. 在签名 Mac 上准备 Apple Developer Program 团队的 Developer ID Application 证书及对应私钥。按 [Apple 证书指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) 由 Account Holder 创建证书。
2. 运行 `security find-identity -v -p codesigning` 确认可用的 Developer ID Application 身份。存在多个身份时，通过 `QUOTALENS_SIGN_ID` 指定该证书的 40 位指纹。
3. 在签名 Mac 的终端运行 `xcrun notarytool store-credentials QuotaLens-Notary`。根据提示在本机配置公证凭据。团队已有公证配置时可以设置 `QUOTALENS_NOTARY_PROFILE` 为其名称。请勿在源码、聊天或构建日志中填写密码、私钥或验证码。

## 构建和发布

执行 `./build.sh --release` 会签名卸载工具、主程序和 DMG，并将 DMG 上传到 Apple 公证服务。脚本只有在 Apple 接受、票据装订、签名与 Gatekeeper 检查以及镜像校验成功后才将正式包写入下载目录。以本次成功输出的路径为准。

发布前在另一台 Mac 上使用实际下载渠道测试首次安装和覆盖升级。请检查系统联网和离线时的打开行为、升级后手动账号列表与顺序、单独退出和卸载流程。测试覆盖升级前请退出旧版，不要运行卸载工具。

参考 [Apple 公证工作流](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。
