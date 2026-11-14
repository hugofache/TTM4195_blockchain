# TTM4195 Blockchain Assignments

This repository contains my coursework for **TTM4195 – Blockchain** at NTNU. It documents practical work with the Bitcoin blockchain, transaction construction, digital signatures, UTXOs, multisignature wallets, and Ethereum smart contracts.

## Assignments

### Assignment 1 – Bitcoin blockchain exploration

The first assignment analyzes Bitcoin mainnet data for a target block and day. The analysis uses the [mempool.space REST API](https://mempool.space/docs/api/) and UTC timestamps.

The target block is **880216**, and the target day is **2025-01-21 UTC**. The report covers:

- Bitcoin supply issued up to the target block and the remaining theoretical supply
- Transaction counts and transaction fees on the target day
- Bitcoin difficulty adjustments and the most recent difficulty decrease
- Inter-block times and comparison with an exponential distribution
- Block counts in ten-minute intervals and comparison with a Poisson distribution

The Python scripts in `Assignment 1/` retrieve and process the data. `target_day_blocks.json` stores the retrieved block data so that the analysis can be repeated without unnecessarily querying the public API again. The folder also contains the written report and submitted PDF files.

### Assignment 2 – Bitcoin transactions and wallets

The second assignment uses Bitcoin testnet to work through the lifecycle of transactions and wallet operations. It covers:

- Finding blocks and transactions in the testnet blockchain
- Inspecting SegWit witness data and public-key hashes
- Creating, signing, and broadcasting raw transactions
- Working with UTXOs, transaction outputs, change, and fees
- Embedding a message using an `OP_RETURN` output
- Creating and spending from a 2-of-3 multisignature address

The assignment notes and final report are in `Assignment 2/`. The recorded transaction IDs, block ID, public keys, multisignature address, and redeem script provide references for the completed testnet exercises.

### Assignment 3 – Privacy-preserving Ethereum smart contract

The third assignment develops **Crypto-Koiene**, a Solidity smart contract for renting cabins on the Ethereum **Sepolia testnet**, inspired by DNT and NTNUI cabins. The project explores privacy-preserving blockchain design using signed vouchers, commitment hashes, and view functions, while discussing the trade-offs between privacy, transparency, automation, and gas efficiency.

The Solidity implementation is in `Assignment 3/crypto-koiene/`, and the folder also contains the project proposal, presentation, report, assignment briefs, and presentation notes.

## Repository structure

```text
Assignment 1/
├── script1.py ... script6.py       # Data collection and analysis scripts
├── target_day_blocks.json           # Cached target-day block data
├── Report/                          # LaTeX source and generated report
└── *.pdf                            # Assignment brief and submission

Assignment 2/
├── Hugo_Fache_Assignment2.txt      # Commands, intermediate results, and submissions
├── Report/                          # LaTeX source and generated report
├── Quickstart revised guide.pdf    # Supporting guide
└── Assignment 2_2026.pdf           # Assignment brief

Assignment 3/
├── crypto-koiene/                   # Solidity smart contract project
├── CryptoKoiene_Report.pdf          # Project report
├── CryptoKoiene_Presentation.pdf   # Project presentation
└── presentation notes.txt          # Presentation notes
```

## Reproducing Assignment 1

From the `Assignment 1/` directory, install the Python dependency if needed:

```bash
pip install requests
```

Run the scripts in order:

```bash
python script1.py
python script2.py
python script3.py
python script4.py
python script5.py
python script6.py
```

The scripts expect access to the public mempool.space API. They use the target block/day recorded above and save the collected day data to `target_day_blocks.json`.

## Notes

- This is an academic coursework repository, not a production blockchain application.
- Assignment 1 uses Bitcoin **mainnet** data; Assignment 2 uses Bitcoin **testnet**; Assignment 3 uses Ethereum **Sepolia testnet**.
- Generated PDFs and LaTeX build artifacts are retained to document the submitted work.
- Public blockchain APIs are rate-limited, so cached responses should be reused where possible.
