/**
 * SystemParams model for CP-ABE system
 * Stores the public parameters of the CP-ABE system
 */
export interface SystemParams {
  /**
   * Generator element g in the pairing group
   * Part of the system's public parameters
   */
  g: string;

  /**
   * Precomputed pairing value e(g, g)^alpha
   * Critical for encryption and decryption operations
   */
  e_gg_alpha: string;

  /**
   * List of hash function types available in the system
   * Example: ["SHA256", "SHA512"]
   */
  hashFunctions: string[];

  /**
   * ISO 8601 timestamp of system initialization
   */
  createdAt: string;
}
