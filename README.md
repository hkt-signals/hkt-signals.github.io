# HKT dashboard

Is Hookit (HKT) the launchpad to watch on Ink? `collect.ps1` adds a row an hour to `data/hourly.csv`, `daily.ps1` adds Ink, Base and Robinhood Chain figures to `data/daily.csv`, and `index.html` draws both. `state/rivals.csv` and `state/others.csv` list the pools of coins launched outside Hookit. Add events by editing `data/events.csv`. Research, not investment advice.

Each run starts the next one after a 20-minute timer (the `wait` environment). To stop the updates, disable the workflow under Actions.
