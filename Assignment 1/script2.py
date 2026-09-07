import requests
from datetime import datetime, timezone
import json

TARGET_DAY = "2025-01-21"

def get_block_stats(height):
    hash_url = f"https://mempool.space/api/block-height/{height}"
    block_hash = requests.get(hash_url).text
    block_url = f"https://mempool.space/api/block/{block_hash}"
    return requests.get(block_url).json()

def gather_day_blocks(start_height):
    blocks_data = []
    
    print(f"Scanning blocks around {start_height} to find all blocks on {TARGET_DAY}...")
    
    # 1. Walk backwards to find the first block of the day
    current_height = start_height
    while True:
        block = get_block_stats(current_height)
        block_date = datetime.fromtimestamp(block['timestamp'], timezone.utc).strftime('%Y-%m-%d')
        
        if block_date < TARGET_DAY:
            first_block_height = current_height + 1
            break
        current_height -= 1
        
    print(f"First block of the day: {first_block_height}")
    
    # 2. Walk forwards from the first block until the day ends
    current_height = first_block_height
    while True:
        block = get_block_stats(current_height)
        block_date = datetime.fromtimestamp(block['timestamp'], timezone.utc).strftime('%Y-%m-%d')
        
        if block_date > TARGET_DAY:
            break
            
        blocks_data.append({
            'height': block['height'],
            'timestamp': block['timestamp'],
            'tx_count': block['tx_count']
        })
        print(f"Collected Block {block['height']} ({block['tx_count']} txs)")
        current_height += 1
        
    # Save to a JSON file so we don't have to hit the API again
    with open('target_day_blocks.json', 'w') as f:
        json.dump(blocks_data, f, indent=4)
        
    print(f"\nDone! Collected {len(blocks_data)} blocks. Saved to target_day_blocks.json")

gather_day_blocks(880216)