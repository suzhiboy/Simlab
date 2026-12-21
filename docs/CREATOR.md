# 社区创作 · API 1

## 22A · 开发板模型

在仓库根目录使用 Python 3.9+，生成目录必须尚不存在。安装后重启，在新建工程中选择 Slate 40。

```powershell
python examples/model.py .build-local/slate
python tools/simpack.py build .build-local/slate
python tools/simpack.py install .build-local/slate.simpack
```

在[板包](SIMPACK.md)五个文件旁可增加 board.glb。参考 [生成器](../examples/model.py) 和 [校验器](../tools/simpack.py)。单文件最多 64 KiB，整包最多 256 KiB。GLB 2.0 使用米，Y 向上，板顶中心为原点，X 沿排针递增。顶点范围换算成毫米为 X ±31、Y −2.1 至 8.1、Z ±12.1。排针、丝印及 PC13 灯由工作台叠加，作者只需提供板体和固定器件。

首版使用单场景、单节点、单网格、单图元的静态三角形。变换须烘焙到顶点，使用一个连续的 FLOAT VEC3 POSITION 缓冲区，偏移为零，不带索引、材质、纹理、外部引用或扩展。只读取几何数据，工作台生成法线并使用现有深蓝材质。通用建模软件直接导出的复杂 GLB 需要先简化。无模型时沿用原始板卡外观。

1000 × 640 · 1600 × 1000

## 22B · 排针编辑

在「扩展管理器 → 端子编辑」选择已加载的板型，点击两个端子交换映射。重复点击取消选择。G 与 3V 受面包板电源跨接约束固定。切换来源或重置会放弃当前草稿。将 pins.json 导出到自己的板包源目录，使用独立 ID 或递增版本再打包。编辑不会改变正在运行的板卡。

1000 × 640 · 1600 × 1000

## 22C · 基础元件

从[琥珀灯](../examples/amber.simpart)复制一个 UTF-8 JSON 文件，保留 .simpart 后缀，限 4096 字节。名称 1–16 字符，颜色为六位 RGB。行为和端子顺序必须匹配，支持 led（A +、K −）、button（COM、NO）、switch（COM、OUT）、probe（IN）。各行为复用对应的内置模型和电路。

在「元器件库 → 模板」载入文件，卡片在本次会话可搜索、拖放和重复使用。已放置的实例将内置行为、名称和颜色随工程保存，接收者不需要安装模板。重新启动后如需创建新实例，可再次导入。

1000 × 640 · 1600 × 1000

## 22D · 实验说明与分享

打开「工程 → 实验说明与分享」，填写标题（64 字以内）、步骤与预期信号（各 4096 字以内）。应用后保存工程，或直接导出含固件、布局、依赖和可用调试快照的 .simlabpack。可重建源码包需先成功编译 .simfw，再从工程菜单导出。导出只包含已编译版本，外部板包请单独提供。

接收者安装匹配的板包并重启后，从「工程 → 导入工程包」打开，回到「实验说明与分享」查看步骤。导入不会启动固件。说明为纯文本，旧工程可以不含 instructions 字段。

1000 × 640 · 1600 × 1000

## 22E · 离线创作 SDK

使用仓库中的 Python 3.9+ 与标准库即可生成样例，无需重新编译主程序。请指定一个不存在的目录。

~~~powershell
python tools/creator.py init .build-local/workshop
python tools/creator.py part .build-local/workshop/amber.simpart
python tools/creator.py check .build-local/workshop
python tools/simpack.py install .build-local/workshop/board.simpack
~~~

重启后打开 workshop/lesson.simlab，从工程菜单查看实验说明。按 F5，检查琥珀灯和 PC13 数字探针，停止后导出运行包。新实例可从元器件库导入 amber.simpart。示例沿用本地评估许可，发布自己的内容前请替换板包说明和许可并核对所有资源授权。

- [creator.py](../tools/creator.py) 的 init 生成板包源目录 board、board.simpack、amber.simpart 和 lesson.simlab。part 单独检查模板。check 是 PC13 入门套件的预检，重建临时包并核对摘要、引脚、元件实例、实验说明和随附 blink_uart 固件。自定义固件请在工作台验收。
- 改板后递增 manifest.json 版本，运行 python tools/simpack.py build .build-local/workshop/board，安装后重启。为新板新建工程并重新接线、放置模板和保存实验。旧工程保留原始版本锁。
- 预检不执行固件，不替代电路运行测试。运行 ./tests/verify.ps1 -Vulkan 可验证原始样例生成、独立安装、工程载入、打包重开、手动启动及 LED 状态。
