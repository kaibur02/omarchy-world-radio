# Natural Earth country geometry

`CountryData.js` contains simplified 1:110m Admin 0 country boundaries from
[Natural Earth Vector v5.1.2](https://github.com/nvkelso/natural-earth-vector/releases/tag/v5.1.2).
Natural Earth map data is in the public domain under the
[Natural Earth terms of use](https://www.naturalearthdata.com/about/terms-of-use/).

The bake script uses the release's
[`ne_110m_admin_0_countries.geojson`](https://github.com/nvkelso/natural-earth-vector/blob/v5.1.2/geojson/ne_110m_admin_0_countries.geojson).
Regenerate the library from the repository root with
`python3 tools/bake-countries.py`. The script caches and checksums the release
download. To use an existing local copy, pass its path as the first argument.
