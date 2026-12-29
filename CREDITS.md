# Credits

## 3D Models

- **River otter** (`assets/models/river_otter.glb`)
  by Poly by Google — https://poly.pizza/m/dJW3JeUWXQ-
  License: CC-BY 3.0 (https://creativecommons.org/licenses/by/3.0/)
  Optional (off by default — `SeaOtter.use_asset_model`). When enabled it is posed on its back
  and recoloured at runtime via `shaders/otter.gdshader`.

The default sea otter is built in-engine from primitive meshes (`scripts/otter_model.gd`).

## Map Data

- **Natural Earth** 1:50m land polygons — https://www.naturalearthdata.com/ (public domain).
  Rendered to `assets/map/world_equal_earth.png` (Equal Earth projection) by `tools/make_world_map.py`.
- **NOAA ETOPO1** 1 arc-minute global relief — https://doi.org/10.7289/V5C8276M (public domain).
  Converted to `assets/map/world_elevation.png` by `tools/make_elevation.py`.
- **NOAA Global Drifter Program** annual mean currents — https://www.aoml.noaa.gov/phod/gdp/,
  accessed from https://erddap.aoml.noaa.gov/gdp/erddap/ (climatology: Laurindo, Mariano and Lumpkin, 2017,
  https://doi.org/10.1016/j.dsr.2017.04.009). License: CC-BY 4.0 (https://creativecommons.org/licenses/by/4.0/).
  Gaps filled and converted to `assets/map/world_currents.png` by `tools/make_currents.py`.
