/**
 * User model for CP-ABE system
 * Represents a registered user in the blockchain network
 */
export interface User {
  /**
   * Unique identifier for the user
   */
  userId: string;

  /**
   * List of attributes assigned to this user
   * Used for access control policy evaluation
   */
  attributes: string[];

  /**
   * User's certificate for authentication
   * Stores the X.509 certificate for identity verification
   */
  certificate: string;

  /**
   * Optional user email for operator visibility.
   */
  email?: string;

  /**
   * Optional organization label.
   */
  organization?: string;

  /**
   * Active key version for this user.
   */
  keyVersion?: number;

  /**
   * Flag indicating if user has been revoked
   * Revoked users cannot access any protected resources
   */
  isRevoked: boolean;

  /**
   * ISO 8601 timestamp of user registration
   */
  createdAt: string;
}
