# Layer-Guided Adaptive Radiance Reuse (LGARR): comparison methods

Experimental extension of the original origin-aware sky. Existing sky models, historical suite, and landscape presets are retained. The new study is separate (`--publication-family=lgarr`).

## Algorithm

Every frame, render an upper-hemisphere equirectangular atlas at the camera origin. Two RGBA16F attachments store cloud transfer `(premultiplied RGB, transmittance)` and aurora emission `(RGB, unused alpha)`. The atlas is rebuilt at the current time, including animation. The atmospheric and stellar background is evaluated for the actual ray. Cloud transfer is composed as `L = L_background * T + L_cloud`; the aurora contribution precedes cloud transfer, exactly as in the direct evaluator. The atlas build uses the same procedural functions and settings as the direct method. The cloud early-termination threshold still depends on background brightness, which is an additional approximation when reusing cloud transfer from a different ray.

For normalized ray origin `o = (origin - skyCenter)/S`, camera origin `c`, unit direction `d`, and a complete horizontal layer `[h0,h1]`, define `q(h) = o.xz + (h-o.y)*d.xz/d.y`. The reference atlas direction is `normalize((q((h0+h1)/2).x, (h0+h1)/2, q((h0+h1)/2).y) - c)`. Reconstruct the actual quantized atlas texel direction `r`, not just the unquantized lookup. The horizontal separation is affine in height. Its Euclidean norm is convex, hence the maximum over the interval is attained at one of the endpoints:

`E = max(||q(h0)-q_ref(h0)||, ||q(h1)-q_ref(h1)||)`.

The optical path ratio for equal vertical thickness is `r.y/d.y`. The heuristic combines endpoint separation and footprint difference scaled by feature frequency, optical path ratio deviation and angular difference. Aurora uses the inverse curtain width as its spatial sensitivity. The maximum RGBA difference from the four adjacent atlas texels is added as a local variation indicator. Accept if the sum is no greater than the selected dimensionless threshold. Otherwise evaluate that layer directly. This is **not a rigorous upper bound on radiance error**: an isolated density feature can lie between samples, and the cloud and aurora radiance integrators include nonlinear extinction, phase, jitter and adaptive sample counts. The study measures the resulting quality/performance tradeoff instead of assuming correctness.

The method deliberately falls back to the original evaluator for cheap modes, synthetic fields, non-unit local influence or independent field scale `S != R`. This preserves the existing field-coordinate convention (the volume integrators use `xi - direction`). Individual layer queries starting within/above the slab, with grazing direction, or with rejected error indicators fall back as well. No temporal history or extra scene geometry is needed. The proposal targets **volumetric modes 4–6**, not the cheap procedural sky. The original prototype used nearest atlas texels; the schema-4 LGARR variant reconstructs the four neighboring texels with a continuous confidence transition.

## Methods

- Origin-aware distance: direct matched-budget reference (64 view, 6 light, 128 aurora, stride 2 in studio).
- Direction atlas: same independent layer atlas; no parallax correction or gate, except layer-domain eligibility.
- Layer reprojection: midpoint parallax correction without the uncertainty gate.
- LGARR: midpoint reprojection with endpoint, path-length, angular footprint and local radiance-variation gates; per-layer exact fallback.
- High-sample reference: same model, 256 view, 16 light, 512 aurora, stride 1. Independent of atlas approximation, but a numerical reference rather than physical ground truth. The same deterministic jitter and footprint convention is retained.

## Current study

LGARR is now a comparison, not the proposed method. In schema 4, the LGARR variant reconstructs the atlas with periodic bilinear filtering, weighted local variation, a cloud tolerance multiplier of 0.65, and a smooth blend to direct evaluation between 60% and 100% of the error threshold. Direction atlas and layer reprojection remain nearest-neighbor controls. Refer to [the current research protocol](RAY_STUDY.md) for the full experiment grid, data and verification. The earlier nearest-neighbor LGARR pilot is superseded.
