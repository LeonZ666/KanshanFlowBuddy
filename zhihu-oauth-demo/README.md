# Kanshan FlowBuddy OAuth

知乎账号 OAuth Hello World。

本地地址只能预览页面，无法完成知乎登录。请先部署到 Cloudflare、Sealos 等在线平台，再将下面的公网回调地址登记到知乎开放平台：

```text
部署后配置
```

```bash
npm test
npm run check
npm start
```

打开 <http://127.0.0.1:4173/> 预览页面。如果回调地址显示“部署后配置”，请在部署完成后运行 `zhihu-hackathon` Skill 提供的 `configure_callback.mjs`。只有部署后的公网页面可以测试授权，最终确认必须由用户本人完成。

## 看山桌面端联调

本地预览可查看服务状态和五项用户数据接口。真实授权需要部署到公网 HTTPS，并把 `https://<部署域名>/auth/callback` 登记为该知乎应用的回调。使用 Skill 的 `configure_callback.mjs` 写入相同地址。

- 部署环境以服务端 Secret 注入 `ZHIHU_OAUTH_APP_KEY` 和 `ZHIHU_ACCESS_SECRET`。
- 向知乎确认用户资料响应中的稳定账号标识字段，然后将字段名配置为 `ZHIHU_OAUTH_SUBJECT_FIELD`。昵称和头像只用于展示。
- 在 Xcode 构建设置中将 `KANSHAN_OAUTH_BACKEND_URL` 指向已部署服务的 HTTPS 基础路径。
- 从看山「设置与账号」发起登录，在知乎授权页由用户本人确认。桌面端要求能核验知乎返回的 `state`，并取得稳定身份，才会开启账号记忆。

本地预览的 OAuth App Key 和 CLI Access Secret 使用 macOS 钥匙串。Web 示例中的 OAuth Token 和桌面登录交换状态存放在服务进程内存中。联调涉及兑换中的状态时，请让请求落在同一个服务实例。

## 容器部署

以本目录为构建上下文，在运行 Docker 或兼容容器的平台构建镜像。公网 HTTPS 由反向代理或部署平台提供，转发到容器的 HTTP 端口 `4173`。平台提供 `PORT` 时，服务和健康检查使用该端口。

```bash
docker build -t kanshan-oauth .
docker run --rm -p 127.0.0.1:4173:4173 \
  --env ZHIHU_OAUTH_APP_KEY \
  --env ZHIHU_ACCESS_SECRET \
  --env ZHIHU_OAUTH_SUBJECT_FIELD \
  kanshan-oauth
```

命令中的变量从调用方环境传入。托管部署时从平台的运行时 Secret 注入密钥。容器保留单实例并使用 `/api/health` 做健康检查。公网域名确定后，用 Skill 写入实际的 `https://<公网域名>/auth/callback`，重建镜像，并在知乎开放平台登记相同地址。

直接使用 Node 主机时，安装 Node.js 22 或更新版、`/usr/bin/curl` 和系统的 CA 证书，在本目录运行 `HOST=0.0.0.0 PORT=4173 npm start`，其余配置与容器部署相同。
