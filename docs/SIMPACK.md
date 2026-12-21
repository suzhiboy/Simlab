# 离线开发板包 · API 1

在项目根目录用 Python 3.9+ 执行以下命令。安装后重启 Run-Managed.cmd，在「新建工程 → 开发板」选择 Cross 40。默认板仍为 Blue Pill。Cross 40 把 PC13 从 J2.2 移到 J2.5，PA0 移到 J2.2。

```powershell
python tools/simpack.py build examples/cross40
python tools/simpack.py check examples/cross40.simpack
python tools/simpack.py install examples/cross40.simpack
```

安装目录为 Windows 的 `%APPDATA%/SimLab/boards/<id>/`。每个版本保存一份 ZIP，active.json 指向当前版本。可用 install 重新选择保留的旧版。相同 ID 和版本只接受相同字节。校验和写入在临时目录中完成，最后原子替换指针。失败时旧指针仍有效，已写入但未启用的归档可重试。隔离测试可指定安装参数 --root 并将桌面环境变量 SIMLAB_BOARD_ROOT 设为同一绝对路径。

## 活动栏扩展管理器

左侧四格图标打开扩展管理器。管理操作依赖 PATH 中的 Python 3.9+，已装板卡的运行由桌面端独立处理。默认只读取本机目录。安装、禁用、启用、切换和卸载需重启后生效。禁用保留归档，卸载清除该板所有版本及校验记录。内置板和 MCU 不可卸载。工程缺少指定版本时，安装相同摘要的原包后再打开。

- 「导出」将当前版本原样保存到新 .simpack 文件，不覆盖已有文件。工程包不包含开发板，跨机迁移时请另带板包。
- 「回滚」校验上次成功使用的归档。版本菜单按数字从高到低排序。老版本工具留下的历史包若没有独立摘要，请先用可信原件重新安装。损坏的同版本归档不会被自动覆盖，请先备份可用版本。
- 当前 API 只允许依赖内置 MCU，拒绝板间依赖和依赖环。精确版本必须相同，^1.x.y 选择主版本 1 中不低于指定值的最高可用版本。内置 MCU 版本为 1.0.0。
- 命令行操作示例如下。添加 --root 可切换到隔离目录。

```powershell
python tools/simpack.py list
python tools/simpack.py disable simlab.board.cross
python tools/simpack.py enable simlab.board.cross
python tools/simpack.py select simlab.board.cross --version "^1.0.0"
python tools/simpack.py export simlab.board.cross --output backup.simpack
python tools/simpack.py rollback simlab.board.cross
```

## 使用静态索引

在线索引默认显示上一次成功同步的缓存。没有预设公共源。输入 HTTPS 地址和从可信渠道获得的索引文件 SHA-256 小写十六进制摘要，点击同步。索引更新时需同时更新摘要。下载前核对域名，安装器检查同源、长度、摘要、版本和 MCU 依赖，不跟随重定向。索引最多 64 KiB、100 项。刷新失败保留旧缓存。摘要依赖可信来源，不能独立证明作者身份。当前未提供发布者签名验证。

以下为格式示例，域名为占位符。实际索引必须使用自己有权分发的资源，按实际字节数和 SHA-256 填写。

```json
[{"id":"simlab.board.cross","version":"1.0.0","author":"Lab","license":"Local evaluation","url":"https://boards.example/cross.simpack","size":1686,"sha256":"441c7c020af07c2469829ecbb5c21dc6b894e4daa341b57ea44d69ce5abf00ae","dependency":"^1.0.0"}]
```

## 编写自己的包

复制 [cross40](../examples/cross40) 到新目录，修改 ID、名称、版本、接线、README 和许可。目录名不要带点。源文件采用 UTF-8，构建时统一 LF。ZIP 根目录包含五个必需文件，可附加 [board.glb](CREATOR.md)，最大 256 KiB，每项最多 64 KiB，支持存储和 Deflate。拒绝额外路径、链接、脚本和任意依赖。README.md、LICENSE 仅作为说明保存。将其余三个文件的 JSON 对象按文件名组成对象后使用 [JSON Schema](board.schema.json) 校验。离线工具用标准库额外检查重复键、端子集合、资源上限与保留 ID。

首版只接受同款 F103C8、dual20 内置模型、低有效 PC13 灯及相同端子集合的排列。板面中心为原点，J1、J2 沿 +X 排列，Z 分别为 −10.16 和 +10.16 mm。每排 20 针，间距 2.54 mm。G、3V 分别表示地和 3.3 V。首次实验预接电源轨，因此这两类端子的槽位固定。R、VB、5V 只占孔。所有 GPIO 各出现一次。布局按逻辑端点换算物理孔位。不同机械布局、额外资源或芯片需要新版 API。

SHA-256 用于检查完整性。当前没有签名或发布者认证，请仅安装可信来源。示例仅供本机验证，未完成再分发许可审查。
