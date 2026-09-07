import json
import requests

# Load your target day blocks
with open('target_day_blocks.json', 'r') as f:
    blocks = json.load(f)

# Ensure they are sorted chronologically by height
blocks = sorted(blocks, key=lambda x: x['height'])

# Fetch the block right before our day started to get the first interval
first_height = blocks[0]['height']
prev_height = first_height - 1

print(f"Fetching previous block ({prev_height}) for the first interval...")
hash_url = f"https://mempool.space/api/block-height/{prev_height}"
block_hash = requests.get(hash_url).text
prev_block = requests.get(f"https://mempool.space/api/block/{block_hash}").json()

# Combine timestamps: previous block + all target day blocks
timestamps = [prev_block['timestamp']] + [b['timestamp'] for b in blocks]

# Calculate the differences in seconds
inter_block_times = []
for i in range(1, len(timestamps)):
    # difference in seconds
    diff = timestamps[i] - timestamps[i-1] 
    inter_block_times.append(diff)

# 20 minutes = 1200 seconds, 30 minutes = 1800 seconds
over_20_count = sum(1 for t in inter_block_times if t > 1200)
over_30_count = sum(1 for t in inter_block_times if t > 1800)

print(f"Total blocks mined on target day: {len(blocks)}")
print(f"Instances > 20 minutes: {over_20_count}")
print(f"Instances > 30 minutes: {over_30_count}")