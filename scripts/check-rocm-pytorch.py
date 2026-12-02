#!/usr/bin/env python3
"""Check ROCm PyTorch with a small CPU/GPU comparison; not a stress test."""

import os
import sys
from importlib.metadata import PackageNotFoundError, version


def main():
    import torch

    print("Python:", sys.version.split()[0], flush=True)
    print("PyTorch:", torch.__version__, flush=True)
    print("PyTorch location:", torch.__file__, flush=True)
    try:
        sdk_version = version("rocm-sdk-core")
    except PackageNotFoundError:
        sdk_version = "not packaged separately"
    print("ROCm SDK:", sdk_version, flush=True)
    print("HIP build version:", torch.version.hip, flush=True)
    print("GPU available:", torch.cuda.is_available(), flush=True)
    if not torch.version.hip:
        raise RuntimeError("This PyTorch build does not have ROCm support.")
    if not torch.cuda.is_available():
        raise RuntimeError("ROCm cannot access the GPU; check device access and runtime libraries.")
    if os.environ.get("HSA_OVERRIDE_GFX_VERSION"):
        raise RuntimeError("Unset HSA_OVERRIDE_GFX_VERSION to check the real GPU architecture.")

    device = torch.cuda.get_device_properties(0)
    print("GPU:", device.name, flush=True)
    print("Architecture:", getattr(device, "gcnArchName", "unknown"), flush=True)
    print("VRAM GiB:", round(device.total_memory / 2**30, 2), flush=True)

    # Small integer-valued FP32 products have exact sums at this scale.
    # Check host/device transfers and GEMM against an independent CPU execution.
    torch.set_num_threads(1)
    a = (torch.arange(128 * 128, dtype=torch.float32).reshape(128, 128) % 17) - 8
    b = a.T.contiguous()
    expected = a @ b
    with torch.inference_mode():
        result = a.to("cuda") @ b.to("cuda")
        torch.cuda.synchronize()
        torch.testing.assert_close(result.cpu(), expected, rtol=0, atol=0)
    print("PASS: GPU matrix multiplication matches CPU results.", flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"FAIL: {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)
        sys.exit(1)
