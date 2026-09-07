import requests
from datetime import datetime, timezone

def get_target_block(height):
    # 1. Get the block hash
    hash_url = f"https://mempool.space/api/block-height/{height}"
    block_hash = requests.get(hash_url).text
    
    # 2. Get the block details
    block_url = f"https://mempool.space/api/block/{block_hash}"
    block_data = requests.get(block_url).json()
    
    # 3. Extract transaction count and timestamp
    tx_count = block_data['tx_count']
    timestamp = block_data['timestamp']
    
    # Convert timestamp to a readable UTC date
    target_date = datetime.fromtimestamp(timestamp, timezone.utc)
    
    print(f"Block Height: {height}")
    print(f"Transaction Count: {tx_count}")
    print(f"Target Day: {target_date.strftime('%Y-%m-%d')} (UTC)")

# Test our candidate
get_target_block(862848)