# Discount Signature helper script
# Project:CryptoKoiene

from eth_account import Account

# Replace the following values as needed
contract = "" # address
CHAIN_ID = 11155111 # Sepolia
buyer = "" # address
discount= 500 # bps
loyalty = 200 # bps
nonce = # ?
private_key = "" # private key of discount signer


# EIP712 disctionary (+ voucher)
eip712_data = {
        "types": {
            "EIP712Domain": [
                {"name": "name", "type": "string"},
                {"name": "version", "type": "string"},
                {"name": "chainId", "type": "uint256"},
                {"name": "verifyingContract", "type": "address"},
            ],
            "DiscountVoucher": [
                {"name": "buyer", "type": "address"},
                {"name": "discountBps", "type": "uint16"},
                {"name": "loyaltyBps", "type": "uint16"},
                {"name": "nonce", "type": "uint256"},
            ]
        },
        "domain": {
            "name": "CryptoKoiene",
            "version": "1",
            "chainId": CHAIN_ID,
            "verifyingContract": contract
        },
        "primaryType": "DiscountVoucher",
        "message": {
            "buyer": buyer,
            "discountBps": discount,
            "loyaltyBps": loyalty,
            "nonce": nonce
        }
    }

signer = Account.from_key(private_key)
signed_msg = signer.sign_typed_data(full_message=eip712_data)
print(f"signature: {signed_msg.signature.hex()}")

