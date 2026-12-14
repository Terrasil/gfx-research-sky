# gfx-research-sky

[![C++20](https://img.shields.io/badge/C%2B%2B-20-00599C.svg)](https://en.cppreference.com/w/cpp/20)
[![OpenGL 4.6](https://img.shields.io/badge/OpenGL-4.6-5586A4.svg)](https://www.opengl.org/)
[![CMake](https://img.shields.io/badge/CMake-3.25%2B-064F8C.svg)](https://cmake.org/)

A procedural sky renderer for testing how the origin of a reflected ray affects the position of clouds and auroral bands in water.

[Scenes](#scenes) · [Method](#method) · [Build](#build) · [Controls](#controls) · [Experiments](#experiments) · [References](#references)

| Aurora Fjord | Balloon Lake |
|:---:|:---:|
| [![An aurora reflected between a lakeside cabin and snow-covered mountains.](docs/aurora-fjord.webp)](docs/aurora-fjord.webp) | [![Hot-air balloons above a lake under a volumetric daytime sky.](docs/balloon-lake.webp)](docs/balloon-lake.webp) |
| Follow the reflected auroral bands across the fjord. | Compare the reflected clouds against the fixed shoreline. |

Select either render to open the full 3840 × 2160 image.

## Scenes

The **Scene** tab offers *Balloon Lake* and *Aurora Fjord*. Select a landscape to load its camera and frozen sky. **Restore figure preset** resets the view. **F9** saves the current frame without the GUI. Select *Original studio* to return to the original objects. The standard publication suite always switches back to the studio.

### Export

Run either command in PowerShell from the project root after building. The script defaults to 3840 × 2160. Use `-Width 1920` for a quick check or `-Exe` to select another executable.

```powershell
.\export_gallery.ps1
.\out\build\gfx-research-sky.exe --gallery --gallery-width=3840 --gallery-out=results/gallery
```

The exporter writes two sets of four PNGs, a camera and sky manifest and a regional comparison table. Use `--gallery-single` in addition to `--gallery` for two clean fixed-distance frames. A build supporting GLFW Null and OSMesa can use `--headless-gallery` instead of `--gallery`. Validate a complete export with `python tests/check_gallery.py <directory>` and Pillow.

Balloon Lake uses volumetric daylight with 80 view steps and six light samples. Aurora Fjord uses 176 auroral steps. Gallery-specific illumination, star colors and curtain orientation are compiled separately from the studio shader. Procedural triangles form the terrain, buildings, trees and balloons. A planar mirror supplies the reflected foreground. In the clear lake region the sky ray uses the rasterized water surface with a small deterministic normal perturbation. Geometry changes are isolated from the studio shader by a separate compile-time variant. The night preset sets cloud coverage to zero to isolate auroral emission.

The difference table compares linear RGB before tone mapping with the origin-aware explicit-position rendering for the same view. The open lake mask uses a sky contribution strictly between 0.70 and 0.80. The comparison includes fixed reflected geometry. Only the fixed-distance path isolates reconstruction. The other contrasts include representation changes. These scenes are separate from timed runs.

## Method

With ray origin $\mathbf o$, unit direction $\mathbf d$, world anchor $\mathbf s_0$, query distance $R$ and field scale $S$, the common evaluator receives

```math
\mathbf q=\mathbf o+R\mathbf d,\qquad
\boldsymbol\xi=\frac{\mathbf q-\mathbf s_0}{S},\qquad
\mathbf o_{\rm eff}=\boldsymbol\xi-\frac{R}{S}\mathbf d.
```

The directional control uses $\mathbf s_0+R\mathbf d$. The finite-sphere control uses its world-space intersection. Background and reflected rays share the evaluator and retain their own origins. Explicit rasterized world position isolates depth-reconstruction error within each representation.

The analytic slab uses constant extinction $\sigma=0.8$ over a finite ray interval $[a,b]$, with a varying source $S_e(t)=0.65+0.30\cos(\phi+\omega(t-a))$. The double-precision reference evaluates

```math
L=L_{\rm bg}e^{-\sigma \ell}
 + C_e\left[0.65(1-e^{-\sigma\ell})
    + 0.30\sigma\operatorname{Re}\left(
       e^{i\phi}\frac{e^{(-\sigma+i\omega)\ell}-1}{-\sigma+i\omega}
      \right)\right],\quad \ell=b-a.
```

The GPU path integrates the same source with midpoint samples. The volumetric cloud workloads use Beer-Lambert transmission and front-to-back integration. See [implementation notes](docs/IMPLEMENTATION.md) for volumetric cloud and aurora settings.

## Build

Use CMake 3.25 or newer, a C++20 compiler, Ninja, Python 3.10 or newer and a desktop OpenGL 4.6 driver. CMake detects a sibling `gfx-research-base` checkout and downloads missing dependencies into its `thirdparty` directory.

```powershell
python -m pip install jinja2
cmake -S . -B out/build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build out/build --parallel
ctest --test-dir out/build --output-on-failure
.\out\build\gfx-research-sky.exe
```

Run these commands from the repository root. For a different Base location, pass `-DGFX_RESEARCH_BASE_LOCAL_PATH=path/to/gfx-research-base` at configuration time. On Linux, launch `./out/build/gfx-research-sky`.

## Controls

Launch `gfx-research-sky.exe` for the Sky, Scene, Camera and Tests tabs. The Sky tab exposes the query distance and optional fixed field scale. Available scenes include cheap clouds and aurora, volumetric day and night, volumetric aurora, a synthetic field and the analytic slab.

**Tests** runs the smoke, quick or full benchmark, with a separate button for the invariant null checks. Choose a suite family before starting. Each GUI run writes to a new subdirectory under `results/publication`.

## Experiments

```powershell
python -m pip install numpy Pillow moderngl glcontext
.\out\build\gfx-research-sky.exe --publication-smoke --publication-family=all --publication-output=results/sky-smoke
python tools/validate_slab.py --output results/sky-analytic
.\out\build\gfx-research-sky.exe --publication-suite --publication-family=all --publication-output=results/sky-paper
python tools/analyze_publication.py results/sky-paper
```

The main full profile uses 1080p, 1440p and 4K. The field-scale sweep compares fixed $S=30$ with coupled $S=R$ under the same camera and scene. Use `--publication-family=volumetric`, `cheap` or `synthetic` to focus the run. The analytic slab samples three origins, three query radii and three integration budgets against the independent exact integral.

| Output | Contents |
|---|---|
| `analytic_slab.csv` | Absolute and RMS light-transport error in the controlled slab |
| `field_scale_comparison.csv` | HDR differences with fixed and coupled spatial scale |
| `quality.csv` / `null.csv` | Reconstruction error and representation equivalence |
| `raw.csv` / `hdr/` | GPU queries and linear HDR captures |

The analytic oracle applies to the synthetic slab. Numerical reconstruction comparisons within the volumetric workloads use explicit world positions. The two evaluations support distinct claims about geometric queries and about reconstruction.

## References

1. Andrew Schneider and Nathan Vos. [The Real-Time Volumetric Cloudscapes of Horizon Zero Dawn](https://www.guerrilla-games.com/read/the-real-time-volumetric-cloudscapes-of-horizon-zero-dawn). SIGGRAPH, 2015.
2. Orion Sky Lawlor and Joe Genetti. [Interactive Volume Rendering Aurora on the GPU](https://dspace.zcu.cz/items/0bd963cb-b034-4899-8f0c-515ccd7c92e0). Journal of WSCG, 2011.
3. A. J. Preetham, Peter Shirley and Brian Smits. [A Practical Analytic Model for Daylight](https://doi.org/10.1145/311535.311545). SIGGRAPH, 1999.

## Factorized origin-aware ray study

The proposed **Factorized ray** evaluates the original procedural field separately for every screen and reflected ray. It uses algebraically factorized six-node light-cone quadrature, shared aurora interval boundaries and bounded Gaussian support pruning. It does not allocate or build a radiance atlas. The experimental Adaptive ray additionally reconstructs light optical depth between verified anchors. Direction atlas, layer reprojection and the improved bilinear LGARR remain comparison methods.

See [research protocol](docs/RAY_STUDY.md) for the mathematical model, comparison methods, limitations, and experiment grid.

Select **Tests → Suite family → Origin-aware ray study**, then **Run full suite**, or run in PowerShell after building Release:

```powershell
.\Run_Ray_Study.ps1 -Profile smoke
.\Run_Ray_Study.ps1 -Profile full
.\Run_Ray_Study.ps1 -Profile gallery
```

The gallery exports sixteen matched 4K landscape images. Use `-Exe .\out\build\gfx-research-sky.exe` for another build directory. The script validates benchmark completeness and compresses the results. All outputs are in `results`. For raw CLI runs, execute `python tools/analyze_lgarr.py <output-directory>` after completion.
