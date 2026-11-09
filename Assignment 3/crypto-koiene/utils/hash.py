# Commitment hash helper script
# Project: CryptoKoiene

from eth_abi import encode
from eth_utils import keccak
import datetime

# Replace following values as needed
days = #?
token_id = #?
buyer = "" # address

start_date  = int(datetime.datetime.now().timestamp())
end_date = start_date + 60 * 60 * 24 * days
salt = bytes.fromhex("abc1230000000000000000000000000000000000000000000000000000000000") # 32 bytes

# abi.encode
encoded_data = encode(
    ["address", "uint256", "uint256", "uint256", "bytes32"],
    [buyer, token_id, start_date, end_date, salt]
)

commitment_hash = keccak(encoded_data).hex()
print("Commitment Hash: 0x" + commitment_hash)

