# Kindle Personal Dashboard

A landscape desk dashboard for KOReader on Kindle. Version 2.0 was tested on a Kindle Basic 2 with an 800 × 600 landscape display.

![Personal Dashboard with sample data](docs/dashboard.png)

- Clock, date, battery, and Wi-Fi status
- Bengaluru weather, humidity, and air quality
- Bengaluru 22KT and 24KT gold prices in INR per gram, with changes from the previous day
- A main month calendar with tappable adjacent-month previews
- KOReader Night Mode support and regional e-ink updates

## Install

1. Install KOReader on your Kindle.
2. Copy the entire `personaldashboard.koplugin` directory into KOReader’s `plugins` directory. On a Kindle connected over USB, this is typically `koreader/plugins/`.
3. Restart KOReader and open **Personal Dashboard** from the Tools menu. Hold the screen to exit.

The clock and calendar work offline. Weather and gold retain the last successful readings on the device. The dashboard keeps the Kindle awake while open and restores its prior sleep settings when it closes.

## Data sources

Bengaluru weather comes from [Open-Meteo](https://open-meteo.com/). Air quality is a Copernicus Atmosphere Monitoring Service model estimate via the [Open-Meteo Air Quality API](https://open-meteo.com/en/docs/air-quality-api), expressed on the U.S. AQI scale. The plugin formats and rounds readings for display.

Gold prices come from [GoodReturns Bengaluru](https://www.goodreturns.in/gold-rates/bangalore.html) through an undocumented JSON endpoint. It can change or become unavailable. Gold refreshes at 11 AM and 11 PM IST, weather and AQI refresh every four hours, and cached values are marked when stale.

## Development

See [development and Kindle deployment](docs/development.md) for cloning, testing, installing over USB or SSH, and keeping machine-specific data private.

Based on [DucNg’s Digital Clock plugin](https://github.com/DucNg/digitalclock.koplugin). Distributed under the [GNU Affero General Public License v3](LICENSE).
