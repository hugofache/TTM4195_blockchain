import json
from datetime import datetime, timezone

with open('target_day_blocks.json', 'r') as f:
    blocks = json.load(f)

blocks = sorted(blocks, key=lambda x: x['timestamp'])
timestamps = [b['timestamp'] for b in blocks]

# --- Part 1: Any non-overlapping 10-minute interval with >= 3 blocks ---
# A greedy approach: find the first block, see how many fall within 10 mins (600s).
# If >= 3, count it, and jump past that window to find the next.
part1_count = 0
i = 0
while i < len(timestamps):
    start_time = timestamps[i]
    end_time = start_time + 600
    
    # Count blocks in this 10-min window
    blocks_in_window = 0
    j = i
    while j < len(timestamps) and timestamps[j] < end_time:
        blocks_in_window += 1
        j += 1
        
    if blocks_in_window >= 3:
        part1_count += 1
        i = j  # Jump past this window to ensure non-overlapping
    else:
        i += 1 # Move to the next block and try again

# --- Part 2: Fixed 10-minute intervals starting from midnight UTC ---
# Target day started at midnight UTC. Unix timestamp for 2025-01-21 00:00:00 UTC:
midnight_timestamp = int(datetime(2025, 1, 21, tzinfo=timezone.utc).timestamp())

# Create 144 empty buckets (144 * 10 mins = 24 hours)
fixed_intervals = [0] * 144 

for ts in timestamps:
    # Calculate which 10-min bucket (0 to 143) this timestamp falls into
    seconds_since_midnight = ts - midnight_timestamp
    bucket_index = seconds_since_midnight // 600
    
    # Ensure it's within our 24-hour target day
    if 0 <= bucket_index < 144: 
        fixed_intervals[bucket_index] += 1

part2_count = sum(1 for count in fixed_intervals if count >= 3)

print(f"Part 1 (Any non-overlapping intervals >= 3 blocks): {part1_count}")
print(f"Part 2 (Fixed intervals from midnight >= 3 blocks): {part2_count}")