(function () {
  "use strict";

  const MAX_DIMENSION = 256;
  const MIN_DIMENSION = 3;
  const WASM_CANDIDATES = [
    "../../_build/wasm-gc/release/build/examples/medical_convolution/wasm/wasm.wasm",
    "../../_build/wasm-gc/debug/build/examples/medical_convolution/wasm/wasm.wasm",
  ];
  const REQUIRED_EXPORTS = [
    "memory",
    "medical_prepare",
    "medical_run",
    "medical_input_ptr",
    "medical_output_ptr",
    "medical_width",
    "medical_height",
    "medical_image_count",
    "medical_matrix_nnz",
    "medical_ready",
  ];

  const ui = {
    engineState: document.getElementById("engine-state"),
    engineSource: document.getElementById("engine-source"),
    dimension: document.getElementById("metric-dimension"),
    matrix: document.getElementById("metric-matrix"),
    nnz: document.getElementById("metric-nnz"),
    memory: document.getElementById("metric-memory"),
    time: document.getElementById("metric-time"),
    algorithm: document.getElementById("metric-algorithm"),
    uploadButton: document.getElementById("upload-button"),
    fileInput: document.getElementById("file-input"),
    runButton: document.getElementById("run-button"),
    status: document.getElementById("status"),
    sourceCanvas: document.getElementById("source-canvas"),
    resultCanvas: document.getElementById("result-canvas"),
    sourceMeta: document.getElementById("source-meta"),
    resultMeta: document.getElementById("result-meta"),
  };

  let wasmExports = null;
  let currentImage = null;
  let busy = false;

  function setEngineState(text, state) {
    ui.engineState.textContent = text;
    ui.engineState.className = "engine-state" + (state ? " " + state : "");
  }

  function setStatus(text, isError) {
    ui.status.textContent = text;
    ui.status.className = "status" + (isError ? " error" : "");
  }

  function formatInteger(value) {
    return new Intl.NumberFormat("en-US").format(value);
  }

  function setActiveMetric(element, active) {
    element.classList.toggle("is-active", active);
  }

  function drawPlaceholder(canvas, label) {
    const context = canvas.getContext("2d", { willReadFrequently: true });
    context.fillStyle = "#000000";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.fillStyle = "#6e7773";
    context.font = "11px Cascadia Mono, Consolas, monospace";
    context.textAlign = "center";
    context.textBaseline = "middle";
    context.fillText(label, canvas.width / 2, canvas.height / 2);
  }

  function resetTelemetry() {
    ui.dimension.textContent = "—";
    ui.matrix.textContent = "—";
    ui.nnz.textContent = "—";
    ui.memory.textContent = "—";
    ui.time.textContent = "—";
    ui.algorithm.textContent = "CSR / SpMV";
    setActiveMetric(ui.time, false);
  }

  async function loadWasm() {
    const override = new URLSearchParams(window.location.search).get("wasm");
    const candidates = override ? [override] : WASM_CANDIDATES;
    let lastError = null;

    for (const candidate of candidates) {
      const url = new URL(candidate, document.baseURI).href;
      try {
        const response = await fetch(url, { cache: "no-store" });
        if (!response.ok) {
          throw new Error("HTTP " + response.status + " " + response.statusText);
        }
        const bytes = await response.arrayBuffer();
        if (bytes.byteLength < 8) {
          throw new Error("Wasm 文件为空");
        }
        const instantiated = await WebAssembly.instantiate(bytes, {});
        const exports = instantiated.instance.exports;
        for (const name of REQUIRED_EXPORTS) {
          if (!(name in exports)) {
            throw new Error("缺少 Wasm 导出: " + name);
          }
        }
        if (!(exports.memory instanceof WebAssembly.Memory)) {
          throw new Error("导出 memory 不是 WebAssembly.Memory");
        }
        return { exports, url };
      } catch (error) {
        lastError = error;
      }
    }

    const reason = lastError ? lastError.message : "未知错误";
    if (window.location.protocol === "file:") {
      throw new Error(
        "无法通过 file:// 加载 Wasm。请先运行 moon build --target wasm-gc --release，并从仓库根目录启动 HTTP 服务。原始错误: " + reason
      );
    }
    throw new Error(
      "无法加载 wasm-gc 构建产物。请先运行 moon build --target wasm-gc --release。原始错误: " + reason
    );
  }

  async function decodeImageFile(file) {
    if (!file.type.startsWith("image/")) {
      throw new Error("请选择 PNG、JPEG、WebP、GIF 或 BMP 图像文件。");
    }
    if (typeof createImageBitmap === "function") {
      return createImageBitmap(file);
    }
    return new Promise(function (resolve, reject) {
      const image = new Image();
      const objectUrl = URL.createObjectURL(file);
      image.onload = function () {
        URL.revokeObjectURL(objectUrl);
        resolve(image);
      };
      image.onerror = function () {
        URL.revokeObjectURL(objectUrl);
        reject(new Error("图像解码失败。"));
      };
      image.src = objectUrl;
    });
  }

  function makeSyntheticImage() {
    const canvas = document.createElement("canvas");
    canvas.width = 192;
    canvas.height = 144;
    const context = canvas.getContext("2d");
    context.fillStyle = "#080a0a";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.fillStyle = "#454b48";
    context.beginPath();
    context.ellipse(96, 72, 73, 55, 0, 0, Math.PI * 2);
    context.fill();
    context.fillStyle = "#858d88";
    context.beginPath();
    context.ellipse(71, 60, 22, 17, -0.18, 0, Math.PI * 2);
    context.fill();
    context.fillStyle = "#d4dad5";
    context.beginPath();
    context.ellipse(123, 88, 13, 10, 0.25, 0, Math.PI * 2);
    context.fill();
    context.strokeStyle = "#b8beb9";
    context.lineWidth = 1;
    context.beginPath();
    context.moveTo(36, 72);
    context.lineTo(156, 72);
    context.moveTo(96, 18);
    context.lineTo(96, 126);
    context.stroke();
    return canvas;
  }

  function preparePixels(source, sourceWidth, sourceHeight) {
    const scale = Math.min(1, MAX_DIMENSION / Math.max(sourceWidth, sourceHeight));
    const width = Math.max(MIN_DIMENSION, Math.round(sourceWidth * scale));
    const height = Math.max(MIN_DIMENSION, Math.round(sourceHeight * scale));
    const workCanvas = document.createElement("canvas");
    workCanvas.width = width;
    workCanvas.height = height;
    const context = workCanvas.getContext("2d", { willReadFrequently: true });
    context.imageSmoothingEnabled = true;
    context.imageSmoothingQuality = "high";
    context.drawImage(source, 0, 0, width, height);

    const rgba = context.getImageData(0, 0, width, height).data;
    const grayscale = new Float64Array(width * height);
    const display = new Uint8ClampedArray(width * height * 4);
    for (let index = 0; index < grayscale.length; index += 1) {
      const offset = index * 4;
      const gray = Math.round(
        rgba[offset] * 0.299 + rgba[offset + 1] * 0.587 + rgba[offset + 2] * 0.114
      );
      grayscale[index] = gray;
      display[offset] = gray;
      display[offset + 1] = gray;
      display[offset + 2] = gray;
      display[offset + 3] = 255;
    }
    return { width, height, grayscale, display };
  }

  function drawGrayscale(canvas, width, height, pixels) {
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext("2d", { willReadFrequently: true });
    context.putImageData(new ImageData(pixels, width, height), 0, 0);
  }

  function drawEdgeResult(width, height, values) {
    const pixels = new Uint8ClampedArray(width * height * 4);
    for (let index = 0; index < values.length; index += 1) {
      const value = Math.max(0, Math.min(255, Math.round(values[index])));
      const offset = index * 4;
      pixels[offset] = value;
      pixels[offset + 1] = value;
      pixels[offset + 2] = value;
      pixels[offset + 3] = 255;
    }
    drawGrayscale(ui.resultCanvas, width, height, pixels);
  }

  function prepareImage(source, sourceWidth, sourceHeight) {
    if (!wasmExports) {
      throw new Error("Wasm 尚未就绪。");
    }
    if (sourceWidth < MIN_DIMENSION || sourceHeight < MIN_DIMENSION) {
      throw new Error("图像尺寸至少需要 3 x 3 px。");
    }

    const prepared = preparePixels(source, sourceWidth, sourceHeight);
    const count = prepared.width * prepared.height;
    const base = wasmExports.medical_prepare(prepared.width, prepared.height);
    if (base < 0 || wasmExports.medical_ready() !== 1) {
      throw new Error("Wasm 无法为该尺寸构建 Sobel 稀疏矩阵。");
    }

    const inputPointer = wasmExports.medical_input_ptr();
    if (inputPointer % 8 !== 0) {
      throw new Error("Wasm 输入缓冲区未按 f64 对齐。");
    }
    const memory = new Float64Array(wasmExports.memory.buffer);
    memory.set(prepared.grayscale, inputPointer / 8);

    currentImage = {
      width: prepared.width,
      height: prepared.height,
      count,
      grayscale: prepared.grayscale,
    };

    drawGrayscale(ui.sourceCanvas, prepared.width, prepared.height, prepared.display);
    ui.resultCanvas.width = prepared.width;
    ui.resultCanvas.height = prepared.height;
    drawPlaceholder(ui.resultCanvas, "AWAITING EXECUTION");

    const matrixSize = count * count;
    const nnz = wasmExports.medical_matrix_nnz();
    const saved = (1 - nnz / matrixSize) * 100;
    ui.dimension.textContent = prepared.width + " x " + prepared.height;
    ui.matrix.textContent = count + " x " + count;
    ui.nnz.textContent = formatInteger(nnz);
    ui.memory.textContent = Math.max(0, saved).toFixed(4) + "%";
    ui.time.textContent = "—";
    ui.algorithm.textContent = "CSR / SpMV";
    setActiveMetric(ui.time, false);
    ui.sourceMeta.textContent = prepared.width + " x " + prepared.height + " px / GRAY8";
    ui.resultMeta.textContent = "AWAITING EXECUTION";
    ui.runButton.disabled = false;
    setStatus(
      "稀疏算子已就绪。矩阵 " + count + " x " + count + "，NNZ " + formatInteger(nnz) + "。"
    );
  }

  async function handleUpload(file) {
    if (busy || !file) {
      return;
    }
    busy = true;
    ui.uploadButton.disabled = true;
    ui.runButton.disabled = true;
    setStatus("正在解码图像并构建稀疏算子…");
    try {
      const source = await decodeImageFile(file);
      try {
        prepareImage(source, source.width, source.height);
      } finally {
        if (typeof source.close === "function") {
          source.close();
        }
      }
    } catch (error) {
      currentImage = null;
      resetTelemetry();
      drawPlaceholder(ui.resultCanvas, "NO VALID RESULT");
      ui.resultMeta.textContent = "ERROR";
      setStatus("[ERROR] " + error.message, true);
    } finally {
      ui.fileInput.value = "";
      ui.uploadButton.disabled = false;
      busy = false;
    }
  }

  function executeConvolution() {
    if (busy || !wasmExports || !currentImage) {
      return;
    }
    busy = true;
    ui.runButton.disabled = true;
    ui.uploadButton.disabled = true;
    setStatus("正在执行 CSR SpMV…");

    try {
      const started = performance.now();
      const result = wasmExports.medical_run();
      const elapsed = performance.now() - started;
      if (result !== 1) {
        throw new Error("Wasm SpMV 执行失败。");
      }

      const outputPointer = wasmExports.medical_output_ptr();
      if (outputPointer % 8 !== 0) {
        throw new Error("Wasm 输出缓冲区未按 f64 对齐。");
      }
      const output = new Float64Array(
        wasmExports.memory.buffer,
        outputPointer,
        currentImage.count
      );
      drawEdgeResult(currentImage.width, currentImage.height, output);
      ui.time.textContent = elapsed.toFixed(2) + " ms";
      setActiveMetric(ui.time, true);
      ui.resultMeta.textContent = "SOBEL MAGNITUDE / NORMALIZED";
      setStatus("[OK] 边缘检测完成，Wasm SpMV 耗时 " + elapsed.toFixed(2) + " ms。");
    } catch (error) {
      ui.resultMeta.textContent = "EXECUTION ERROR";
      setStatus("[ERROR] " + error.message, true);
    } finally {
      ui.runButton.disabled = false;
      ui.uploadButton.disabled = false;
      busy = false;
    }
  }

  ui.uploadButton.addEventListener("click", function () {
    if (!busy) {
      ui.fileInput.click();
    }
  });
  ui.fileInput.addEventListener("change", function () {
    handleUpload(ui.fileInput.files && ui.fileInput.files[0]);
  });
  ui.runButton.addEventListener("click", executeConvolution);

  drawPlaceholder(ui.sourceCanvas, "NO SOURCE IMAGE");
  drawPlaceholder(ui.resultCanvas, "NO RESULT");

  (async function boot() {
    ui.uploadButton.disabled = true;
    try {
      const loaded = await loadWasm();
      wasmExports = loaded.exports;
      setEngineState("ONLINE", "ready");
      ui.engineSource.textContent = loaded.url;
      prepareImage(makeSyntheticImage(), 192, 144);
      ui.uploadButton.disabled = false;
      setStatus("Wasm 已加载；当前为内置测试影像。可上传图像或直接执行边缘检测。");
    } catch (error) {
      setEngineState("OFFLINE", "error");
      ui.engineSource.textContent = "wasm-gc / load failed";
      ui.uploadButton.disabled = false;
      ui.runButton.disabled = true;
      setStatus("[ERROR] " + error.message, true);
    }
  })();
})();
