// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import "./interfaces/IERC4907.sol";

/**
 * @title CryptoKoiene — Decentralized Cabin Rental System
 * @author TTM4195 Group Project
 *
 * @notice Each physical cabin is represented as an ERC-721 NFT with an
 *         ERC-4907 "user" role for short-term tenants.  The contract
 *         implements three privacy-preserving mechanisms from the proposal:
 *
 *         1. Dynamic Pricing (view function, no gas cost)
 *            P = D · S · V · (1 − Dis) · (1 − L) + (W + E) · D
 *
 *         2. Off-chain Signed Attestations (EIP-712 / ECDSA)
 *            Discount eligibility is proved with a signature — no personal
 *            data (student card, financial records) is ever stored on-chain.
 *
 *         3. Commitment Scheme (keccak256 hash)
 *            The buyer submits a commitment hash that hides exact booking
 *            dates.  The seller verifies dates off-chain, then manually
 *            calls setUser() to grant the ERC-4907 tenant role.
 *            Dates are NEVER revealed in on-chain calldata.
 *
 * @dev    Designed for local Remix VM / Sepolia testing.
 *         No external keeper or oracle dependencies.
 */
contract Cabin is ERC721, EIP712, IERC4907 {

    // ═══════════════════════════════════════════════════════════════════
    //                          CONSTANTS
    // ═══════════════════════════════════════════════════════════════════

    /// @dev 100 % expressed in basis points (1 BPS = 0.01 %)
    uint256 private constant BPS_BASE = 10_000;

    /// @dev Maximum eligibility discount: 30 %
    uint256 private constant MAX_DISCOUNT_BPS = 3_000;

    /// @dev Maximum loyalty discount: 15 %
    uint256 private constant MAX_LOYALTY_BPS = 1_500;

    /// @dev Time after which the buyer may cancel an unfulfilled commitment
    uint64 private constant CANCEL_DEADLINE = 7 days;

    // ═══════════════════════════════════════════════════════════════════
    //                       ERC-4907 USER INFO
    // ═══════════════════════════════════════════════════════════════════

    /// @notice Tracks the current tenant (user) of each cabin NFT
    struct UserInfo {
        address user;   // address holding the "user" role
        uint64 expires; // UNIX timestamp — access valid until this time
    }

    /// @dev tokenId => current user info
    mapping(uint256 => UserInfo) internal _users;

    // ═══════════════════════════════════════════════════════════════════
    //                        CABIN METADATA
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Physical attributes of a cabin, stored on-chain.
     *         Maps to the "Identity & Location", "Property Characteristics",
     *         and "Amenities & Status" sections of the proposal.
     */
    struct CabinMetadata {
        string  name;            // e.g. "Fjellhytta Nord"
        string  location;        // GPS coordinates or description
        uint16  bedCapacity;     // number of beds / sleeping spots
        uint8   difficultyIndex; // 1–10 reachability scale
        bool    hasWater;        // running water available
        bool    hasElectricity;  // electricity grid access
        bool    hasWoodSupply;   // wood supply provisions
        bool    isActive;        // true = under active maintenance
    }

    /// @dev tokenId => cabin metadata
    mapping(uint256 => CabinMetadata) public cabinMetadata;

    // ═══════════════════════════════════════════════════════════════════
    //                      CABIN PRICING CONFIG
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Dynamic pricing parameters controlled by the cabin owner.
     *         Used by calculatePrice() to implement the pricing formula.
     */
    struct CabinConfig {
        uint96 valueTier;             // base value per night in wei  (V)
        uint96 seasonalMultiplier;    // demand multiplier in BPS     (S), 10 000 = 1.0×
        uint96 woodCostPerDay;        // daily wood cost in wei       (W)
        uint96 electricityCostPerDay; // daily electricity cost in wei(E)
        uint8  minDuration;           // minimum rental in nights
        uint8  maxDuration;           // maximum rental in nights
        bool   isRentable;            // false = cabin not accepting bookings
    }

    /// @dev tokenId => pricing configuration
    mapping(uint256 => CabinConfig) public cabinConfigs;

    // ═══════════════════════════════════════════════════════════════════
    //                     TOKEN URIs & ADMIN
    // ═══════════════════════════════════════════════════════════════════

    /// @dev tokenId => off-chain metadata URI (e.g. IPFS)
    mapping(uint256 => string) private _tokenURIs;

    /// @notice Platform administrator (contract deployer).
    ///         Can mint cabins, set the discount signer, and fulfill bookings.
    address public admin;

    // ═══════════════════════════════════════════════════════════════════
    //                 EIP-712 DISCOUNT ATTESTATION
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Address of the trusted off-chain issuer that signs discount
     *         vouchers (e.g. a university registrar proving student status).
     *         Set by the admin via setDiscountSigner().
     */
    address public discountSigner;

    /**
     * @notice A discount voucher signed off-chain with EIP-712.
     *         Contains ONLY a tier code — no personal identity data.
     * @param buyer       The wallet address eligible for the discount
     * @param discountBps Eligibility discount in BPS (0–3 000 = 0–30 %)
     * @param loyaltyBps  Loyalty discount in BPS     (0–1 500 = 0–15 %)
     * @param nonce       Unique value to prevent signature replay
     */
    struct DiscountVoucher {
        address buyer;
        uint16  discountBps;
        uint16  loyaltyBps;
        uint256 nonce;
    }

    /// @dev EIP-712 type hash for DiscountVoucher (computed once at compile time)
    bytes32 private constant VOUCHER_TYPEHASH = keccak256(
        "DiscountVoucher(address buyer,uint16 discountBps,uint16 loyaltyBps,uint256 nonce)"
    );

    /// @dev nonce => used?  Prevents replaying the same voucher twice
    mapping(uint256 => bool) public usedNonces;

    // ═══════════════════════════════════════════════════════════════════
    //                   COMMITMENT-BASED BOOKING
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice A booking commitment.  The buyer deposits the full rental
     *         price and submits a hash that hides exact dates.  The seller
     *         verifies everything off-chain, then calls fulfillCommitment()
     *         to release payment and setUser() to grant cabin access.
     *
     * @dev   commitmentHash = keccak256(abi.encode(buyer, tokenId, startDate, endDate, salt))
     *        Exact dates NEVER appear in on-chain calldata.
     */
    struct Commitment {
        address buyer;          // who committed
        uint256 tokenId;        // which cabin (needed to forward payment)
        bytes32 commitmentHash; // hides start/end dates + salt
        uint256 depositAmount;  // full rental price in wei
        uint64  createdAt;      // block.timestamp when committed
        bool    fulfilled;      // true after seller confirms
        bool    cancelled;      // true after buyer cancels
    }

    /// @dev commitmentId => Commitment
    mapping(uint256 => Commitment) public commitments;

    /// @dev Auto-incrementing commitment counter
    uint256 public nextCommitmentId;

    // ═══════════════════════════════════════════════════════════════════
    //                           EVENTS
    // ═══════════════════════════════════════════════════════════════════

    /// @notice Emitted when a new cabin NFT is minted
    event CabinMinted(uint256 indexed tokenId, address indexed owner);

    /// @notice Emitted when cabin physical metadata is created or updated
    event CabinMetadataUpdated(uint256 indexed tokenId);

    /// @notice Emitted when cabin pricing config is created or updated
    event CabinConfigUpdated(
        uint256 indexed tokenId,
        uint96  valueTier,
        uint96  seasonalMultiplier,
        uint8   minDuration,
        uint8   maxDuration,
        bool    isRentable
    );

    /// @notice Emitted when a buyer commits to a booking
    event BookingCommitted(
        uint256 indexed commitmentId,
        address indexed buyer,
        bytes32 commitmentHash,
        uint256 depositAmount
    );

    /// @notice Emitted when the seller fulfills a commitment
    event BookingFulfilled(uint256 indexed commitmentId, address indexed buyer);

    /// @notice Emitted when the buyer cancels an unfulfilled commitment
    event BookingCancelled(uint256 indexed commitmentId, address indexed buyer);

    /// @notice Emitted when the discount signer address is changed
    event DiscountSignerUpdated(address indexed newSigner);

    // ═══════════════════════════════════════════════════════════════════
    //                          MODIFIERS
    // ═══════════════════════════════════════════════════════════════════

    /// @dev Restricts a function to the platform administrator
    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }

    /// @dev Restricts a function to the owner (or approved operator) of a token
    modifier onlyTokenOwner(uint256 tokenId) {
        require(
            _isAuthorized(ownerOf(tokenId), msg.sender, tokenId),
            "Not owner nor approved"
        );
        _;
    }

    // ═══════════════════════════════════════════════════════════════════
    //                         CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @param name_   ERC-721 collection name  (e.g. "CryptoKoiene")
     * @param symbol_ ERC-721 collection symbol (e.g. "CABIN")
     */
    constructor(
        string memory name_,
        string memory symbol_
    ) ERC721(name_, symbol_) EIP712("CryptoKoiene", "1") {
        admin = msg.sender;
    }

    // ═══════════════════════════════════════════════════════════════════
    //                       ADMIN FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Mint a new cabin NFT.  Only callable by admin.
     * @param to      Address that will own the cabin
     * @param tokenId Unique numeric identifier for this cabin
     * @param uri     Off-chain metadata URI (IPFS, Arweave, etc.)
     */
    function mintCabin(
        address to,
        uint256 tokenId,
        string calldata uri
    ) external onlyAdmin {
        _mint(to, tokenId);
        _tokenURIs[tokenId] = uri;
        emit CabinMinted(tokenId, to);
    }

    /**
     * @notice Set (or update) the trusted discount voucher signer.
     * @param signer Address of the off-chain attestation issuer
     */
    function setDiscountSigner(address signer) external onlyAdmin {
        require(signer != address(0), "Zero address");
        discountSigner = signer;
        emit DiscountSignerUpdated(signer);
    }

    // ═══════════════════════════════════════════════════════════════════
    //                     CABIN OWNER FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Set or update the physical metadata for a cabin.
     *         Only the cabin owner (or approved operator) may call this.
     * @param tokenId  The cabin to configure
     * @param metadata Struct containing all physical attributes
     */
    function setCabinMetadata(
        uint256 tokenId,
        CabinMetadata calldata metadata
    ) external onlyTokenOwner(tokenId) {
        cabinMetadata[tokenId] = metadata;
        emit CabinMetadataUpdated(tokenId);
    }

    /**
     * @notice Set or update the pricing configuration for a cabin.
     *         Only the cabin owner (or approved operator) may call this.
     *
     * @param tokenId              The cabin to configure
     * @param valueTier            Base value per night in wei  (V)
     * @param seasonalMultiplier   Demand multiplier in BPS     (S), 10 000 = 1.0×
     * @param woodCostPerDay       Daily wood supply cost in wei (W)
     * @param electricityCostPerDay Daily electricity cost in wei (E)
     * @param minDuration          Minimum rental length in nights
     * @param maxDuration          Maximum rental length in nights
     * @param isRentable           Whether the cabin is accepting bookings
     */
    function setCabinConfig(
        uint256 tokenId,
        uint96  valueTier,
        uint96  seasonalMultiplier,
        uint96  woodCostPerDay,
        uint96  electricityCostPerDay,
        uint8   minDuration,
        uint8   maxDuration,
        bool    isRentable
    ) external onlyTokenOwner(tokenId) {
        require(minDuration <= maxDuration, "Invalid duration bounds");
        require(seasonalMultiplier > 0, "Seasonal multiplier cannot be 0");

        cabinConfigs[tokenId] = CabinConfig({
            valueTier:             valueTier,
            seasonalMultiplier:    seasonalMultiplier,
            woodCostPerDay:        woodCostPerDay,
            electricityCostPerDay: electricityCostPerDay,
            minDuration:           minDuration,
            maxDuration:           maxDuration,
            isRentable:            isRentable
        });

        emit CabinConfigUpdated(
            tokenId,
            valueTier,
            seasonalMultiplier,
            minDuration,
            maxDuration,
            isRentable
        );
    }

    // ═══════════════════════════════════════════════════════════════════
    //                       DYNAMIC PRICING
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Calculate the total rental price (gas-free view function).
     *
     * @dev Implements the proposal pricing formula:
     *
     *      P = D · S · V · (1 − Dis) · (1 − L) + (W + E) · D
     *
     *      where all multipliers use basis points (BPS_BASE = 10 000).
     *      Three sequential divisions maintain wei-level precision for
     *      realistic cabin prices (≥ 0.001 ETH / night).
     *
     * @param tokenId     The cabin to price
     * @param nights      Duration in nights                    (D)
     * @param discountBps Eligibility discount in BPS           (Dis, 0–3 000)
     * @param loyaltyBps  Loyalty discount in BPS               (L,   0–1 500)
     * @return totalPrice Total rental price in wei
     */
    function calculatePrice(
        uint256 tokenId,
        uint256 nights,
        uint256 discountBps,
        uint256 loyaltyBps
    ) public view returns (uint256 totalPrice) {
        CabinConfig memory cfg = cabinConfigs[tokenId];

        require(cfg.isRentable,                   "Cabin not available");
        require(nights >= cfg.minDuration,         "Below minimum duration");
        require(nights <= cfg.maxDuration,         "Above maximum duration");
        require(discountBps <= MAX_DISCOUNT_BPS,   "Discount exceeds 30 %");
        require(loyaltyBps  <= MAX_LOYALTY_BPS,    "Loyalty exceeds 15 %");

        // --- Base cost: V × S × (1 − Dis) × (1 − L) per night ---
        uint256 seasonalValue = uint256(cfg.valueTier)
                                * uint256(cfg.seasonalMultiplier)
                                / BPS_BASE;

        uint256 afterDiscount = seasonalValue
                                * (BPS_BASE - discountBps)
                                / BPS_BASE;

        uint256 afterLoyalty  = afterDiscount
                                * (BPS_BASE - loyaltyBps)
                                / BPS_BASE;

        uint256 baseCost = afterLoyalty * nights;

        // --- Utility cost: (W + E) × D ---
        uint256 utilityCost = ( uint256(cfg.woodCostPerDay)
                              + uint256(cfg.electricityCostPerDay) )
                              * nights;

        totalPrice = baseCost + utilityCost;
    }

    // ═══════════════════════════════════════════════════════════════════
    //                    BOOKING WITH COMMITMENT
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Book a cabin by submitting a commitment hash and paying the
     *         full rental price.  The exact start/end dates remain hidden
     *         inside the hash and are NEVER revealed on-chain.
     *
     *         After this call the seller verifies dates off-chain, then:
     *           1. calls fulfillCommitment() to release payment, and
     *           2. calls setUser() to grant the ERC-4907 tenant role.
     *
     * @dev    commitmentHash = keccak256(abi.encode(buyer, tokenId,
     *                                              startDate, endDate, salt))
     *
     * @param commitmentHash  Booking commitment (hides calendar dates)
     * @param tokenId         Cabin being booked (visible, needed for price)
     * @param nights          Number of nights   (visible, needed for price)
     * @param voucher         Signed discount voucher (zeroed if no discount)
     * @param signature       EIP-712 sig over voucher (empty if no discount)
     * @return commitmentId   ID of the new commitment
     */
    function rentWithCommitment(
        bytes32             commitmentHash,
        uint256             tokenId,
        uint256             nights,
        DiscountVoucher calldata voucher,
        bytes           calldata signature
    ) external payable returns (uint256 commitmentId) {
        require(commitmentHash != bytes32(0), "Empty commitment hash");

        CabinConfig memory cfg = cabinConfigs[tokenId];
        require(cfg.isRentable, "Cabin not available");

        // --- Verify discount voucher (if provided) ---
        uint256 discountBps = 0;
        uint256 loyaltyBps  = 0;

        if (signature.length > 0) {
            _verifyVoucher(voucher, signature);
            require(voucher.buyer == msg.sender, "Voucher not for caller");
            discountBps = voucher.discountBps;
            loyaltyBps  = voucher.loyaltyBps;
        }

        // --- Validate payment ---
        uint256 requiredPrice = calculatePrice(
            tokenId, nights, discountBps, loyaltyBps
        );
        require(msg.value >= requiredPrice, "Insufficient ETH sent");

        // --- Store commitment ---
        commitmentId = nextCommitmentId++;
        commitments[commitmentId] = Commitment({
            buyer:          msg.sender,
            tokenId:        tokenId,
            commitmentHash: commitmentHash,
            depositAmount:  requiredPrice,
            createdAt:      uint64(block.timestamp),
            fulfilled:      false,
            cancelled:      false
        });

        emit BookingCommitted(commitmentId, msg.sender, commitmentHash, requiredPrice);

        // --- Refund excess ETH ---
        if (msg.value > requiredPrice) {
            (bool ok, ) = msg.sender.call{value: msg.value - requiredPrice}("");
            require(ok, "Refund failed");
        }
    }

    /**
     * @notice Seller fulfills a commitment after verifying the booking
     *         details off-chain.  Releases payment to the cabin owner.
     *
     *         The seller should also call setUser() to grant ERC-4907
     *         tenant access (start/end dates are known only off-chain).
     *
     * @param commitmentId  The commitment to fulfill
     */
    function fulfillCommitment(uint256 commitmentId) external onlyAdmin {
        Commitment storage c = commitments[commitmentId];
        require(!c.fulfilled && !c.cancelled, "Already processed");
        require(c.depositAmount > 0,          "No deposit found");

        c.fulfilled = true;

        // Forward rental payment to the cabin owner
        address cabinOwner = ownerOf(c.tokenId);
        (bool ok, ) = cabinOwner.call{value: c.depositAmount}("");
        require(ok, "Payment transfer failed");

        emit BookingFulfilled(commitmentId, c.buyer);
    }

    /**
     * @notice Buyer cancels an unfulfilled commitment and reclaims the
     *         deposit.  Only allowed after CANCEL_DEADLINE has passed
     *         since the commitment was created.
     *
     * @param commitmentId  The commitment to cancel
     */
    function cancelCommitment(uint256 commitmentId) external {
        Commitment storage c = commitments[commitmentId];
        require(msg.sender == c.buyer,         "Not the buyer");
        require(!c.fulfilled && !c.cancelled,  "Already processed");
        require(
            block.timestamp > c.createdAt + CANCEL_DEADLINE,
            "Cancellation deadline not yet reached"
        );

        c.cancelled = true;

        // Refund the full deposit to the buyer
        (bool ok, ) = c.buyer.call{value: c.depositAmount}("");
        require(ok, "Refund failed");

        emit BookingCancelled(commitmentId, c.buyer);
    }

    // ═══════════════════════════════════════════════════════════════════
    //                 EIP-712 VOUCHER VERIFICATION
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @dev Verify that `voucher` was signed by `discountSigner` using
     *      the EIP-712 typed-data standard.  Marks the nonce as used to
     *      prevent replays.
     *
     *      On-chain only the tier code (BPS values) is visible — no
     *      personal identity data (student card, financial records) is
     *      ever stored or transmitted.
     */
    function _verifyVoucher(
        DiscountVoucher calldata voucher,
        bytes           calldata signature
    ) internal {
        require(discountSigner != address(0), "Discount signer not set");
        require(voucher.discountBps <= MAX_DISCOUNT_BPS, "Discount exceeds 30 %");
        require(voucher.loyaltyBps  <= MAX_LOYALTY_BPS,  "Loyalty exceeds 15 %");
        require(!usedNonces[voucher.nonce],              "Nonce already used");

        // Build the EIP-712 struct hash
        bytes32 structHash = keccak256(
            abi.encode(
                VOUCHER_TYPEHASH,
                voucher.buyer,
                voucher.discountBps,
                voucher.loyaltyBps,
                voucher.nonce
            )
        );

        // Combine with the domain separator and recover the signer
        bytes32 digest    = _hashTypedDataV4(structHash);
        address recovered = ECDSA.recover(digest, signature);
        require(recovered == discountSigner, "Invalid voucher signature");

        // Mark nonce as consumed
        usedNonces[voucher.nonce] = true;
    }

    // ═══════════════════════════════════════════════════════════════════
    //                     ERC-4907 FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @notice Set the "user" (tenant) of a cabin NFT and the expiry time.
     * @dev    Only the cabin owner or an approved operator may call this.
     *         The admin/seller should call this AFTER fulfillCommitment()
     *         to grant the buyer cabin access.
     *
     * @param tokenId  The cabin NFT
     * @param user     Address of the new tenant (zero = clear)
     * @param expires  UNIX timestamp — tenant access expires at this time
     */
    function setUser(
        uint256 tokenId,
        address user,
        uint64  expires
    ) public virtual onlyTokenOwner(tokenId) {
        UserInfo storage info = _users[tokenId];
        info.user    = user;
        info.expires = expires;
        emit UpdateUser(tokenId, user, expires);
    }

    /**
     * @notice Get the current tenant address of a cabin.
     * @dev    Returns the zero address if no user is set or the lease has
     *         expired.
     */
    function userOf(
        uint256 tokenId
    ) public view virtual returns (address) {
        if (uint256(_users[tokenId].expires) >= block.timestamp) {
            return _users[tokenId].user;
        }
        return address(0);
    }

    /**
     * @notice Get the expiry timestamp of the current tenant's access.
     * @dev    Returns 0 if no user has ever been set.
     */
    function userExpires(
        uint256 tokenId
    ) public view virtual returns (uint256) {
        return _users[tokenId].expires;
    }

    // ═══════════════════════════════════════════════════════════════════
    //                     ERC-721 OVERRIDES
    // ═══════════════════════════════════════════════════════════════════

    /// @notice Returns the off-chain metadata URI for a cabin
    function tokenURI(
        uint256 tokenId
    ) public view override returns (string memory) {
        return _tokenURIs[tokenId];
    }

    /**
     * @dev Hook called on every transfer (including mint and burn).
     *      Clears the ERC-4907 user role when the cabin changes hands,
     *      as required by the ERC-4907 standard.
     */
    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal virtual override returns (address) {
        address from = super._update(to, tokenId, auth);

        // Clear the tenant role when ownership changes
        if (from != to && _users[tokenId].user != address(0)) {
            delete _users[tokenId];
            emit UpdateUser(tokenId, address(0), 0);
        }

        return from;
    }

    /// @dev ERC-165: Advertise support for ERC-4907 in addition to ERC-721
    function supportsInterface(
        bytes4 interfaceId
    ) public view virtual override returns (bool) {
        return
            interfaceId == type(IERC4907).interfaceId ||
            super.supportsInterface(interfaceId);
    }
}
