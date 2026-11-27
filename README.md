# GBPJPY H1 Donchian — MT5 EA robustness audit & repair pack

A from-scratch GBPJPY H1 Donchian breakout Expert Advisor, presented as an **audit-and-repair package**. The repo has two versions of the same idea: an “as received” `.mq5` with realistic execution defects, and a repaired build with closed-bar signals, risk-% sizing, and hard risk limits. The README is the audit. Tester numbers below are **not** a profit claim.

## Features (repaired)

- Closed-bar Donchian only (shifts `2 .. 1+period`). New entries on the first tick of a new H1 bar. No shift-0 channel.
- Risk-% lot sizing from current equity and the (possibly widened) SL distance. Lots are floored to `SYMBOL_VOLUME_STEP` and never rounded up through the risk cap. After a loss the next lot is a fresh calculation — never a multiple of the previous lot.
- Daily max loss of 2% of start-of-day equity: close this EA’s positions, block new entries until the next server day. SOD equity is persisted in GlobalVariables.
- Max 3 entries per server day.
- Spread filter: skip new entries if spread in **broker points** (`_Point` units) exceeds `InpMaxSpreadPoints` (default 40 = 4.0 pips on 3-digit GBPJPY). Open trades are not closed.
- London session 07:00–16:00 GMT (end exclusive), `InpServerGmtOffset` hours added to server time to get GMT.
- Friday: no new entries after 16:00 GMT; remaining positions closed at 16:30 GMT.
- One position at a time, this symbol + this magic (`InpMagic` default **20261127**).
- ATR(14) × multiplier stops, tick-normalised, widened to `SYMBOL_TRADE_STOPS_LEVEL` / freeze level when needed. TP uses the **widened** SL × RR.
- Every `CTrade` send/modify/close logs its retcode. One retry on requote / price changed / timeout.
- No grid, no martingale, no recovery lots, no pending ladders.

## Audit findings

| ID | Defect (as-received) | How it was proved | How it was fixed |
| --- | --- | --- | --- |
| D1 | Forming-bar channel (live ≠ tester). Donchian includes shift 0. A spike through the channel can fire mid-bar and the bar can close back inside. | Tester: buy 2025.08.05 **13:00:52** @ 196.248 while the H1 bar is still open; bar closes 196.112, back under the prior 20-bar high 196.237. 8/8 IS entries and 14/14 OOS entries are off the hour. [Screenshot](docs/screenshots/02_asr_forming_bar_d1.png) | Repaired reads only the closed bar. Two identical real-tick runs produced the same 1,187 signal/send log lines. All 250 entries in the 17-month check sit on `HH:00:00`. |
| D2 | Martingale. After a losing close, next lot = previous lot × 2 (`InpMartingale=true`). | IS deal list at client defaults: **0.10, 0.20, 0.40, 0.80, 1.60, 3.20, 6.40, 12.80**. [Screenshot](docs/screenshots/01_asr_martingale_and_pip_bug.png) | No last-lot is stored. Lots are always `floor(riskMoney / lossPerLot / step) * step`, then stepped down if that would exceed the risk budget. |
| D3 | Fixed lot, no volume normalisation. `InpLots=0.10` is sent without `SYMBOL_VOLUME_STEP` / `MIN` / `MAX`. | Code: `trade.Buy(lots, …)` / `trade.Sell(lots, …)` with `lots` from `GetLots()` only. | `CRiskManager::CalcLots` floors to step and clamps to min/max. If min volume would exceed the risk budget, the signal is skipped. |
| D4 | Magic number is 0. | Code: no `SetExpertMagicNumber`; `OnInit` leaves CTrade at 0. The tester HTML report has no Magic column, so this is a code proof. | `InpMagic` default 20261127, set on `CTrade` in `OnInit`. Init fails if magic is 0. |
| D5 | No spread filter. | Code has none. Journal of the repaired EA, by contrast, logs spread at every entry and skip. | Skip if `spread_points > InpMaxSpreadPoints`. Forced check with max = 0: 477 skips, 2 entries only on ticks where bid=ask (spread 0, so not *greater than* 0). Open trades were not closed by the filter. |
| D6 | No session, no Friday rule. Trades any hour. | IS: 5/8 entries outside 07:00–16:00 GMT (e.g. 20:41, 21:09). Wide-stop slice: 119/238 outside the window, 5 after Friday 16:00 GMT. | Session + Friday module. Forced check: 0 entries outside 07–16 GMT; Friday close-all at 16:30 GMT (44 events in the 17-month run). |
| D7 | Stacking. A new signal opens another position while one is already open. | At client defaults the 2-pip stop closes in seconds, so stacking never appears. With `InpSlPips=300` (so trades live), **6 GBPJPY positions** were open at 2025.07.09 09:53:41. [Screenshot](docs/screenshots/04_asr_stacking_d7.png) | `PositionsCount()` for this symbol + magic; skip if > 0. Forced check: max simultaneous positions = 1; 212 skips “already open”. |
| D8 | JPY pip/point bug. SL/TP = `InpSlPips * _Point` with `InpSlPips=20`. On 3-digit GBPJPY that is 0.020 = **2.0 pips**, not 20. | First IS sell: 195.241 → SL 195.261, stopped out in **one second**. All 8 IS trades have SL distance 0.020. [Screenshot](docs/screenshots/03_asr_pip_point_d8.png) | SL = ATR(shift 1) × `InpSlAtrMult`, in price. Forced check: SL 29.3–141.0 genuine pips (median 59.1). |
| D9 | Silent order failures. Failed `CTrade` calls are not logged. | Code: `trade.LogLevel(LOG_LEVEL_NO)` and no `ResultRetcode` after Buy/Sell. Tester still prints broker errors (`Invalid stops` × 476, `No money` × 1,562 at 25.6 lots after the martingale ran away). The EA itself is silent. | Every send/modify/close logs `retcode` + description. One retry on requote / price changed / timeout. |
| D10 | No input validation / no `OnDeinit` cleanup. As-received uses raw `iHigh`/`iLow`, so there is no indicator handle to leak — the defect is the missing `OnInit` checks and empty teardown. | Code: `OnInit` always returns `INIT_SUCCEEDED`. No `OnDeinit`. | `OnInit` fails on non-H1, magic 0, non-positive periods/risk, bad session strings. ATR handle is created in `CDonchianSignal::Init` and released in `OnDeinit`. |

**Missing risk (not a numbered code defect):** the as-received EA has no daily-loss lock, no max-trades/day, no session, no spread cap. That absence is the repair offer, not a joke bug.

## How to install

1. Copy `MQL5/Experts/AsReceived/GBPJPY_Donchian_AsReceived.mq5` into `MQL5/Experts/` (any subfolder is fine).
2. Copy `MQL5/Experts/Repaired/GBPJPY_Donchian_Repaired.mq5` into `MQL5/Experts/`.
3. Copy the folder `MQL5/Include/GBPJPY_Donchian_Repaired/` into `MQL5/Include/` (the repaired EA includes `<GBPJPY_Donchian_Repaired\Utils.mqh>` and friends).
4. Compile both files in MetaEditor. Expected result: **0 errors, 0 warnings**.
5. Attach **GBPJPY_Donchian_Repaired** to a **GBPJPY H1** chart. `OnInit` returns `INIT_FAILED` if the timeframe is not H1. If the symbol name does not contain `GBPJPY`, it logs a warning and continues (tester synonyms still run).
6. Load `sets/GBPJPY_H1_IS.set`. Set `InpServerGmtOffset` so that (server time + offset) = GMT. Example: a GMT+2 server → `-2`.
7. Enable AutoTrading.

Do not attach the as-received EA to a live account. It is in this repo so a client can see what was wrong.

## How to test

Strategy Tester, **every tick based on real ticks**, deposit 10,000, GBPJPY H1.

| Window | Dates | File |
| --- | --- | --- |
| In-sample (IS) | 2025.06.01 – 2025.12.31 | `sets/GBPJPY_H1_IS.set` |
| Out-of-sample (OOS) | 2026.01.01 – 2026.11.01 | **the same set file, unchanged** |

**Why these dates, not calendar 2024.** MetaQuotes-Demo’s GBPJPY real-tick archive on this terminal begins **2025.05.27**. A 2024 run reports **0% real ticks** (generated ticks) and the terminal has been crashing at report export on long generated-tick jobs. The spec forbids silently substituting “1 minute OHLC”. The windows were shifted into the 100% real-tick range: seven months IS, then ten months OOS. Broker, model, and history quality are in each HTML report under `docs/reports/`.

Forced checks (repaired EA, 2025.06.01–2026.11.01, 100% real ticks):

1. **Closed-bar / determinism** — two identical runs, 1,187 matching signal+send lines. Entries on `HH:00:00` only.
2. **Daily loss** — `InpDailyLossPercent=0.2`: 160 lock events, close-all, **0** entries later that server day.
3. **Max trades** — `InpMaxTradesPerDay=1`: max 1 entry/day, 213 skips.
4. **Spread** — `InpMaxSpreadPoints=0`: 477 skips; 2 entries on spread-0 ticks; filter does not close open trades.
5. **Session** — defaults: 0 entries outside 07:00–16:00 GMT. Window 10:00–11:00: entries only at 10:00 GMT.
6. **Friday** — 0 entries at/after 16:00 GMT; close-all at 16:30 GMT.
7. **Sizing** — 250 sizing lines match `floor(risk / lossPerLot / step) * step`; none above the risk budget (one printed line sits exactly on the cap).
8. **No martingale** — next lot after a loss is a new risk-% value. It can be larger when ATR is tighter; money at risk stays ~0.5% of equity, never 2× last lot by construction.
9. **One position** — max simultaneous = 1.
10. **JPY stops** — ATR price distances, 29–141 pips, not `_Point * 20`.

## Walk-forward results

Broker: **MetaQuotes-Demo**. Model: every tick based on real ticks. Deposit: 10,000 USD. History quality: **100% real ticks** on both windows.

Declared IS grid (27 passes, highest net result selected): `InpDonchianPeriod` ∈ {20, 30, 40}, `InpSlAtrMult` ∈ {1.5, 2.0, 2.5}, `InpRR` ∈ {1.0, 1.5, 2.0}. Everything else fixed. **Every pass lost money.** The least-bad point was period 20 / ATR 2.5 / RR 1.0 — that is `sets/GBPJPY_H1_IS.set`.

| | Net profit | Max equity DD | Trades | Profit factor |
| --- | ---: | ---: | ---: | ---: |
| Repaired IS (2025.06.01–2025.12.31) | −690.79 | 797.67 (7.95%) | 96 | 0.70 |
| Repaired OOS (2026.01.01–2026.11.01, same set) | −35.33 | 564.02 (5.50%) | 152 | 0.99 |
| As-received IS (client defaults) | −368.14 | 368.14 (3.68%) | 8 | 0.00 |
| As-received OOS (client defaults) | −411.57 | 411.57 (4.12%) | 14 | 0.10 |

Commentary, short and honest:

- The repaired EA is **not** a profitable GBPJPY Donchian. IS lost ~6.9% on 96 trades; OOS was close to flat on 152 trades. OOS was *not* worse than IS. That is luck of a small sample plus a grid that had no winner — not evidence the rules “work live”.
- Selecting the least-bad of 27 losing combinations is still a selection. Treat OOS as a robustness check of **execution** (closed bars, filters, sizing), not as a validation of edge.
- As-received “lost less” only because the 2-pip stop + `Invalid stops` rejected most signals (476 rejects in the 17-month default run). The 8 IS trades that did fill were all losers, lots doubled to 12.8, then 1,562 further signals failed with `No money`. That is not a safer EA.
- The comparison the repair offer cares about is qualitative: stacking, martingale lots, mid-bar entries, missing filters — not “the repaired EA makes more money”. It doesn’t, here.

Full tester HTML (graph + results + deals): [repaired IS](docs/reports/repaired_IS/repaired_IS.htm), [repaired OOS](docs/reports/repaired_OOS/repaired_OOS.htm), [as-received IS](docs/reports/asreceived_IS/asreceived_IS.htm), [as-received OOS](docs/reports/asreceived_OOS/asreceived_OOS.htm).

## Screenshots

| File | What it shows |
| --- | --- |
| [01](docs/screenshots/01_asr_martingale_and_pip_bug.png) | D2 + D8: lot sequence 0.10…12.80 and 2.0-pip stops |
| [02](docs/screenshots/02_asr_forming_bar_d1.png) | D1: mid-bar entry, bar closes back inside the channel |
| [03](docs/screenshots/03_asr_pip_point_d8.png) | D8: 20 × `_Point` = 2 pips on 3-digit GBPJPY |
| [04](docs/screenshots/04_asr_stacking_d7.png) | D7: six overlapping GBPJPY positions |
| [05](docs/screenshots/05_rep_buy_example.png) / [06](docs/screenshots/06_rep_sell_example.png) | Repaired buy and sell, ATR SL/TP, magic 20261127 |
| [07](docs/screenshots/07_compile_asreceived.png) / [08](docs/screenshots/08_compile_repaired.png) | MetaEditor: 0 errors, 0 warnings |
| [09](docs/screenshots/09_rep_skip_journal.png) | Skip reasons (spread / session / Friday / one-position / daily loss) and retcode 10009 |
| [10](docs/screenshots/10_repaired_IS_graph.png) / [11](docs/screenshots/11_repaired_OOS_graph.png) | IS and OOS equity graphs, disclaimer on the image |
| [12](docs/screenshots/12_asr_IS_graph.png) | As-received IS equity (defaults) |

## Inputs

**As-received:** `InpLots=0.10`, `InpDonchianPeriod=20`, `InpSlPips=20`, `InpTpPips=20`, `InpMartingale=true`. No magic input.

**Repaired:** see `sets/GBPJPY_H1_IS.set`. Spread comment on the input: *max spread in broker points (`_Point`); 40 = 4.0 pips on 3-digit GBPJPY*.

`InpServerGmtOffset` is applied year-round. MetaQuotes-Demo is GMT+2 in winter and GMT+3 under EU DST; the set file uses `-2`. If a Friday close or London open looks an hour off in summer, change the offset. The session math itself is GMT.

## Layout

```
README.md
MQL5/Experts/AsReceived/GBPJPY_Donchian_AsReceived.mq5
MQL5/Experts/Repaired/GBPJPY_Donchian_Repaired.mq5
MQL5/Include/GBPJPY_Donchian_Repaired/
  Utils.mqh  Session.mqh  Signal.mqh  RiskManager.mqh  TradeExecutor.mqh
sets/GBPJPY_H1_IS.set
docs/screenshots/
docs/reports/
```

## Disclaimer

This is a coding showcase of an EA audit and repair. It does not guarantee profit, maximum drawdown, or success in any funded-account evaluation. Past tester results are not live results.

## License / reuse

Written for Ugo Coppola’s portfolio and for conversations with clients about EA repair and robustness. It is not a licence to republish this as a Market product, a signal, or a funded-account “pass” without Ugo’s say-so. The as-received EA is a defect exhibit, not a recommended product.
