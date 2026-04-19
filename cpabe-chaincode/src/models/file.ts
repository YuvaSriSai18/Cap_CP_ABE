/**
 * FileMetadata model for CP-ABE system
 * Stores metadata about files protected by CP-ABE
 */
export interface FileMetadata {
  /**
   * Unique identifier for the file
   */
  fileId: string;

  /**
   * User ID of the file owner
   * The owner is responsible for setting access policies
   */
  ownerId: string;

  /**
   * MSP of the owner at the time of registration
   * Used for MSP-based access control
   */
  ownerMSP?: string;

  /**
   * Access policy in LSSS (Linear Secret Sharing Scheme) format
   * Defines which attribute combinations can decrypt the file
   */
  policy: string;

  /**
   * Hash of the encrypted file
   * Ensures file integrity and non-repudiation
   */
  fileHash: string;

  /**
   * Storage path or location reference
   * Points to where the file is physically stored
   * This chaincode does NOT store actual files
   */
  storagePath: string;

  /**
   * Optional IPFS CID when off-chain storage uses IPFS.
   */
  cid?: string;

  /**
   * Optional storage backend identifier (local, ipfs, hybrid).
   */
  storageBackend?: string;

  /**
   * Versioned ciphertext format identifier.
   */
  ciphertextVersion?: string;

  /**
   * Key version associated with this ciphertext.
   */
  keyVersion?: number;

  /**
   * Integrity hash algorithm label.
   */
  integrityHashAlg?: string;

  /**
   * Optional original file name.
   */
  fileName?: string;

  /**
   * ISO 8601 timestamp of file upload/registration
   */
  createdAt: string;
}
