/**
 * PublicKey model for CP-ABE system
 * Represents the decryption key (DKp) for a user
 */
export interface PublicKey {
  /**
   * Reference to the user who owns this key
   */
  userId: string;

  /**
   * Access Key component of the decryption key
   * Unique identifier for traceability
   */
  AK: string;

  /**
   * K component of the decryption key
   * Part of the user's key material
   */
  K: string;

  /**
   * L component of the decryption key
   * Part of the user's key material
   */
  L: string;

  /**
   * Attribute-to-key mapping
   * Maps attributes to their corresponding key components
   */
  attributes: Record<string, string>;

  /**
   * Key version used for revocation and rotation.
   */
  keyVersion?: number;

  /**
   * Optional transform key hint for outsourced decryption.
   */
  transformHint?: string;

  /**
   * Current status of the key
   * ACTIVE: key is valid and can be used
   * REVOKED: key has been revoked and cannot be used
   */
  status: 'ACTIVE' | 'REVOKED';

  /**
   * ISO 8601 timestamp of key generation
   */
  createdAt: string;
}
