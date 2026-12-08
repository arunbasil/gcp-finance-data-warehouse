# Tableau Public 3-View Executive Dashboard Suite + Looker Studio Guide

This guide walks you through connecting **Tableau Public (100% Free Forever)** to your auto-refreshed `conformed` BI marts — plus an optional 5-minute **Looker Studio** direct live BigQuery connection.

---

## Step 1: Set Up the Automated Google Sheets Bridge (2 Minutes)

Because **Tableau Public** does not include a native BigQuery JDBC connector (while paid Tableau Desktop/Cloud does), we use an enterprise **BI Serving Bridge** run strictly under `sa-bi-publisher` (which has read-only access ONLY to the PII-safe `conformed` dataset):

1. Open [sheets.new](https://sheets.new) in your browser and name the spreadsheet:
   `GCP Finance Data Warehouse - Conformed Marts`
2. Click **Share** (top right) → add this Service Account as **Editor**:
   ```text
   sa-bi-publisher@gcp-finance-dw-prod.iam.gserviceaccount.com
   ```
   *(Uncheck "Notify people" and click Share.)*
3. Copy the **Spreadsheet ID** from the browser URL:
   `https://docs.google.com/spreadsheets/d/<SPREADSHEET_ID>/edit`
4. Save it as a GitHub Repository Variable (`TABLEAU_GOOGLE_SHEET_ID`):
   ```bash
   gh variable set TABLEAU_GOOGLE_SHEET_ID --body "<SPREADSHEET_ID>"
   ```
5. Trigger the GitHub Actions workflow (`Daily Enterprise ELT & BI Pipeline`) — within 2 minutes your Google Sheet will automatically populate **5 clean tabs**:
   - `Exec_PnL_Monthly`
   - `Customer_Cohorts`
   - `Customer_Segments`
   - `Product_Margins_Returns`
   - `Sync_Metadata` (live UTC refresh timestamp & row counts!)

---

## Step 2: Create Your Free Tableau Public Account & Connect

1. Go to [public.tableau.com](https://public.tableau.com) → click **Sign Up for Tableau Public** (100% free forever).
2. Download **Tableau Desktop Public Edition** (free macOS app) OR use **Tableau Public Web Authoring** directly in your browser (**Create → Web Authoring**).
3. Under **Connect → To a Server → Google Drive / Google Sheets**:
   - Sign in with the Google account that owns your Sheet.
   - Select `GCP Finance Data Warehouse - Conformed Marts`.
   - Load each tab as a clean data source (`Exec_PnL_Monthly`, `Customer_Cohorts`, `Customer_Segments`, `Product_Margins_Returns`, `Sync_Metadata`).
4. When you click **File → Save to Tableau Public**:
   - **Check the box:** `"Keep my data in sync with Google Sheets and embed my Google credentials"`!
   - Tableau Public will now **auto-refresh your live portfolio dashboard daily** right after GitHub Actions updates the Sheet!

---

## Step 3: Build the 3-View Executive Dashboard Suite

### View 1: Finance P&L & Revenue vs. Budget (`Exec_PnL_Monthly`)
- **Top KPI Banner Cards:**
  - `SUM(Gross Revenue Usd)`
  - `SUM(Refunds Usd)`
  - `SUM(Net Revenue Usd)`
  - `SUM(Gross Margin Usd)`
  - Calculated Field `Gross Margin %`: `SUM([Gross Margin Usd]) / SUM([Net Revenue Usd])`
  - Calculated Field `Budget Variance %`: `(SUM([Net Revenue Usd]) - SUM([Budget Net Revenue Usd])) / SUM([Budget Net Revenue Usd])`
- **Primary Visual (Combo Chart):**
  - Columns: `MONTH(Pnl Month)` (continuous)
  - Rows: `SUM(Net Revenue Usd)` (Bars) + `SUM(Budget Net Revenue Usd)` (Dual-Axis Reference Line, Synchronize Axis)
  - Color bars by positive vs. negative `Budget Variance Usd` (Green = Beat Budget, Amber/Red = Missed Budget).
- **Breakdown Visual (Horizontal Bar / Treemap):**
  - `Department` → `Category` sorted by `SUM(Gross Margin Usd)`, colored by `Gross Margin %`.
- **Interactive Filters:** `Fiscal Year`, `Fiscal Quarter`, `Department`.

### View 2: Customer 360, LTV & Cohort Retention (`Customer_Cohorts` + `Customer_Segments`)
- **Chart 2A — Monthly Acquisition Cohort Retention Heatmap (`Customer_Cohorts`):**
  - Rows: `Cohort Month` (discrete, exact date formatted `YYYY-MM`)
  - Columns: `Months Since Acquisition` (discrete `0` to `12`)
  - Marks: **Square** | Color: `AVG(Retention Rate Pct)` (Blue sequential palette) | Label: `AVG(Retention Rate Pct)` + `%`
- **Chart 2B — Customer Value Tiers & Lifecycle Matrix (`Customer_Segments`):**
  - Stacked bar of `SUM(Total Net Revenue Usd)` by `Customer Value Tier` (`Platinum / VIP`, `Gold`, `Silver`, `Bronze`) split by `Customer Lifecycle Stage` (`Active Repeat`, `At Risk`, `Churned`).
- **Chart 2C — Global LTV Map & Channel Attribution (`Customer_Segments`):**
  - Filled Map on `Country` colored by `SUM(Total Net Revenue Usd)` with tooltip showing `Macro Region`, `Customer Count`, `Avg LTV`, and `Avg Return Rate %`.
  - Bar chart of `Avg LTV` & `Repeat Customers` by `Acquisition Channel Group` (`Paid`, `Organic`, `CRM/Email`).

### View 3: Product Margins & Return/Refund Leakage (`Product_Margins_Returns`)
- **Chart 3A — Profitability Quadrant Scatter Plot:**
  - X-Axis: `SUM(Net Revenue Usd)` | Y-Axis: `Realized Gross Margin %` (`SUM(Gross Profit Usd) / SUM(Net Revenue Usd)`)
  - Detail: `Category` | Color: `Department` | Size: `SUM(Total Units)`
  - Add Average Reference Lines on X and Y to highlight **Stars** (High Rev, High Margin) vs. **Margin Bleeders**.
- **Chart 3B — Return & Refund Leakage Drivers:**
  - Horizontal bar of top 15 `Category` / `Brand` by `SUM(Refund Leakage Usd)` colored by `Return Rate %`.
  - Distribution Center comparison bar: `Distribution Center Name` vs. `Return Rate %` & `Cancel Rate %`.

### Dashboard Footer
- Add a small text box pulling `MAX(Last Synced Utc)` from `Sync_Metadata` so viewers see live proof of daily automated refreshes!

---

## Optional 5-Minute Bonus: Direct Live BigQuery Dashboard in Looker Studio (\$0 Forever)

Want to also show recruiters a BI dashboard querying **BigQuery `conformed` directly via live SQL**?
1. Go to [lookerstudio.google.com](https://lookerstudio.google.com) signed in as your **Normal Non-Admin User (`arunbasil83@gmail.com`)**.
2. Click **Create → Data Source → BigQuery**.
3. Select **My Projects → `gcp-finance-dw-prod` → `conformed` → `mart_exec_pnl_monthly`** (notice `raw` is not even visible to your Normal User — living proof of your Enterprise IAM!).
4. Click **Connect → Create Report** — you now have BOTH a **Tableau Public** portfolio dashboard AND a **live direct-to-BigQuery Looker Studio** dashboard at **\$0/month**!
