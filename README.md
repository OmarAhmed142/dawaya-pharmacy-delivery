# Dawaya — Pharmacy Delivery Platform

![Node.js](https://img.shields.io/badge/Node.js-Express-green)
![MySQL](https://img.shields.io/badge/Database-MySQL-blue)
![License](https://img.shields.io/badge/License-MIT-yellow)

Medicine search and pharmacy delivery platform for Egypt. Search medicines, compare nearby pharmacies by distance and price, order, and track delivery.

## Tech Stack
- **Frontend:** HTML, CSS, JavaScript
- **Backend:** Node.js, Express
- **Database:** MySQL

## Features
- Medicine search with prefix matching and nearby pharmacy results (Haversine distance)
- Pharmacy inventory, pricing per pharmacy, stock management
- Client accounts, cart, orders, payment cards (brand/last4 only)
- Pharmacy dashboard, profile, inventory management
- Governorates and districts coverage: Cairo, Giza, Alexandria, Damietta

## Quick Start
1. Install Node.js and MySQL Server 8.
2. Run `setup_database.bat`, then `run_app.bat`.
3. Open http://localhost:3000

## Project Structure
```text
app/server.js   Express API
app/public/     Frontend pages
db/             Schema and seed SQL
```

## License
MIT
