import requests

def find_last_difficulty_drop(start_adj_block):
    current_adj_block = start_adj_block
    
    while True:
        # Get difficulty of the current epoch block
        url_current = f"https://mempool.space/api/block-height/{current_adj_block}"
        hash_current = requests.get(url_current).text
        block_current = requests.get(f"https://mempool.space/api/block/{hash_current}").json()
        diff_current = block_current['difficulty']
        
        # Get difficulty of the PREVIOUS epoch block (2016 blocks prior)
        prev_adj_block = current_adj_block - 2016
        url_prev = f"https://mempool.space/api/block-height/{prev_adj_block}"
        hash_prev = requests.get(url_prev).text
        block_prev = requests.get(f"https://mempool.space/api/block/{hash_prev}").json()
        diff_prev = block_prev['difficulty']
        
        print(f"Epoch {current_adj_block}: Difficulty = {diff_current}")
        print(f"Epoch {prev_adj_block}: Difficulty = {diff_prev}")
        
        if diff_current < diff_prev:
            print(f"\nFound it! Difficulty decreased at block {current_adj_block}")
            print(f"Drop: {diff_prev} -> {diff_current}")
            break
            
        print("Difficulty increased or stayed the same. Checking previous epoch...\n")
        current_adj_block = prev_adj_block

# We start checking from the most recent adjustment before your target day
find_last_difficulty_drop(878976)