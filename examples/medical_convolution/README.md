# 端侧医疗图像卷积示例

该示例把灰度图像展平为向量，将 3x3 Sobel 卷积构造为 CSR 稀疏矩阵，并通过库自带的 `spmv` 完成边缘检测。Wasm 封装在初始化时构建 `Gx`、`Gy` 两个稀疏算子；点击“执行边缘检测”时只运行 SpMV、梯度幅值计算和归一化，不会重复构造矩阵。

## 构建

在仓库根目录执行：

```bash
moon build --target wasm-gc --release
```

产物位于：

```text
_build/wasm-gc/release/build/examples/medical_convolution/wasm/wasm.wasm
```

## 运行

浏览器不能通过 `file://` 读取 Wasm，请在仓库根目录启动静态 HTTP 服务：

```bash
python -m http.server 8080
```

然后访问：

```text
http://localhost:8080/examples/medical_convolution/
```

页面支持上传 PNG/JPEG/WebP/GIF/BMP 图像；图像会等比缩放至长边不超过 256 px。页面首次打开时会生成一张内置测试影像，可直接点击“执行边缘检测”查看结果。

## 实现说明

- 像素按行优先展平为长度 `W * H` 的向量。
- Sobel `Gx`、`Gy` 分别编码为 `(W * H) x (W * H)` 的 CSR 矩阵。
- 越界邻域直接省略，等价于零填充边界。
- 输出为 `sqrt(Gx^2 + Gy^2)`，再归一化到 `0..255` 用于显示。
- 遥测面板中的 NNZ 为单个 Sobel 梯度矩阵的非零元数量；内存节省率按 `1 - NNZ / (W * H)^2` 计算。

## 测试

```bash
moon test test/medical_convolution_test.mbt
```

测试覆盖矩阵尺寸与边界、Sobel Gx/Gy、梯度幅值、传统双重循环对拍、非矩形输入和空图像。
