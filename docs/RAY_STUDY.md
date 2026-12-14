# Factorized Origin-Aware Ray Integration

## Research question

Can the original origin-aware procedural sky and reflected-ray evaluator be accelerated without spatial radiance caching, loss of view-ray samples, or temporal accumulation? The proposed method evaluates the original ray at each pixel. This study tests a specific implementation and does not establish novelty over all prior volumetric rendering work.

## Proposed method (ID 12)

For ray origin `o` and unit direction `d`, retain the original spatial query `q = o + R*d`. The cloud density, weather, view-step sequence, deterministic jitter, phase, extinction, view transmittance and termination rule remain unchanged. The method is independent of the screen pixel's neighboring rays. Its cloud optimization is algebraic; its aurora optimization truncates negligible Gaussian tails.

### Factorized light-cone quadrature

For standard light budget `N=6`, quadratic interval endpoints are `a_i=(i/N)^2`, `b_i=((i+1)/N)^2`. Let `m_i=(a_i+b_i)/2`, `w_i=b_i-a_i`, and `E(h)` be the light path extent from current height. A unit sequence of cone directions `c_i` is obtained from the same fixed planar rotation as the direct method. In the light basis `(l,r,u)`, define the constant vector `k_i=m_i*(l+s*(r*c_i.x+u*c_i.y))`, where `s` is cone spread. A light probe location is then simply `p+E(h)*k_i`; its quadrature length is `E(h)*w_i`. The optical depth is proportional to `E(h)*sum_i(w_i*rho_i)`.

Compute all six `k_i` once per view ray, and use an explicitly specialized six-node integrator. The first two probes retain the original detail-density evaluation. All original light and view samples are retained. The generic integrator is used for any other light budget. Algebraic reassociation may introduce FP32 rounding differences; it is not bit-identical by construction.

### Bounded aurora support and shared interval endpoints

The original evaluator integrates a Gaussian curtain cross-section over each interval, with midpoint displacement `g` and extent `v=abs(g_right-g_left)`. For width `sigma`, every displacement in that linearized interval is at least `max(abs(g)-v/2,0)` in magnitude. If this exceeds `6*sigma`, the integrand is at most `exp(-18)` (~1.52e-8). Skip its evaluation and streak lookup. This is a bound on the idealized Gaussian kernel, not on the complete physical sky or all floating-point operations. The existing approximate erf is retained on non-pruned intervals.

The first culling stage uses the known maximum amplitude of each sine warp, the normalized noise-channel range, and the maximum change of the warp between endpoints. This permits skipping an entire interval when all curtains are outside the conservative support. The second stage uses the evaluated coordinate and a bound on the change of the sinusoidal curtain center. A small FP32 margin is included. Bounds are separately derived for studio and gallery constants; changing the underlying warp or noise range requires updating those bounds.

Adjacent march intervals share a boundary. Reuse its coordinate rather than recomputing it. Invalidate the stored coordinate whenever an interval is skipped. This reuse is exact in real arithmetic; floating-point reassociation and texture sampling can give small differences. The height-profile quadrature and footprint-dependent width are not reduced. No inter-pixel cache is used.

### Experimental adaptive ray (ID 10)

Uses the same factorization and support culling, plus per-ray light-depth anchors at the start, midpoint and end of an interval spanning four or eight original steps. Interpolate between anchors when the midpoint residual is small, otherwise evaluate the missing sites directly. For nonnegative optical depths `x,y` and `0<a<=1`, the mean-value theorem and `exp(-t)<=1/(1+t)` give `abs(exp(-a*x)-exp(-a*y)) <= abs(x-y)/(1+min(x,y))`. The gate uses this bound for the measured midpoint residual; it **does not bound unmeasured interior samples**. The adaptive tolerance is half the UI value. This variant can be slower when branching and lookahead offset the saved work; it is not the default.

## Comparison methods

| ID | Method | Role |
|---:|---|---|
| 2 | Origin-aware distance | Matched direct reference |
| 9 | High-sample reference | 256 view, 16 light, stride 1, 512 aurora; numerical reference only |
| 6 | Direction atlas | Atlas without parallax correction |
| 7 | Layer reprojection | Atlas with midpoint correction |
| 8 | LGARR smooth | Periodic bilinear reconstruction and continuous uncertainty fallback |
| 11 | Shared boundary | Aurora shared-endpoint ablation only |
| 10 | Adaptive ray | Factorization + support pruning + adaptive light anchors |
| 12 | Factorized ray (proposed) | Factorization + bounded support pruning + shared boundary |

Methods 0, 1, and 3–5 remain historical controls. The proposed method needs no extra atlas or spatial structure. Atlas allocation is lazy and released when a direct method is selected. The common diagnostic target is RGBA16F (8 bytes/pixel), allocated for all methods; the original sky itself has no such requirement. Atlas controls use two RGBA16F images (16 bytes/texel), rebuilt every frame and included in the total GPU time. Diagnostics count work only in quality runs, not in dedicated timing runs.

## Experiments (schema 4)

| Profile | Quality groups / cases | Timing groups / cases | Raw timing samples |
|---|---:|---:|---:|
| smoke | 3 / 24 | 0 / 0 | 96 |
| quick | 3 / 24 | 24 / 168 | 6912 |
| full | 54 / 432 | 96 / 672 | 30336 |

Quality sweep: volumetric day, night, and clouds with aurora; atlas widths 512/1024; tolerances 0.05/0.10/0.20; three static poses, including camera translation/elevation and smaller R. The atlas controls and direct variants run in matched groups. Quality is measured in linear HDR, separately for sky, geometry/reflections, and full image. Timing sweep: 720p, 1080p, 1440p, 2160p; two poses/scales, reflections on/off, two forward/reverse ordering repeats. The light budget is the standard 64/6/2/128. GPU time includes atlas construction where used and sky resolve, but excludes scene G-buffer rendering, swap, one-time allocation, diagnostic readback and initialization. Quality cases have counters enabled, so use the dedicated timing sweep for performance comparisons. Gallery exports eight methods on each of Balloon Lake and Aurora Fjord (16 PNGs) and region-specific RMSE for sky and water against the matched direct reference (28 rows).

Use `Run_Ray_Study.ps1 -Profile smoke`, then `full` and `gallery`. The script validates and packages output. `lgarr_cases.csv` is the plan; `raw.csv` and `summary.csv` contain timestamps; `lgarr_stages.csv` gives atlas/resolve split; `lgarr_quality.csv` gives HDR error metrics; `ray_work.csv` counts actual light marches, active lighting sites, aurora coordinate evaluations and original intervals; `lgarr_reuse.csv` covers atlas decisions. The analyzer exports paired speedups and work fractions. The prefix `lgarr` is retained for compatibility with the earlier runner; schema 4 identifies the current experiment.

## Verification and limitations

`tests/lgarr_egl.py` compiles studio and gallery variants and executes the studio shader. Its additional pilot uses the actual noise-generation compute shader at 64 cubed instead of 128 cubed, 192x108 output, six light probes, 64 view steps, 128 aurora steps, and a mixed sky/reflection fixture. Results are in `results/verification/ray_pilot_quality.csv` and `ray_pilot_timing.csv`. Timing is CPU software-rendered draw+finish wall time, not hardware GPU time. Seven alternating repetitions are retained for each method and mode. The cloud/aurora error is measured against the matched direct method, not physical ground truth. The pilot has not established performance or stability in all production scenes, all camera trajectories or real GPUs. Full desktop build and full benchmark remain to be verified on the user's system; do not cite pilot results as hardware measurements.
