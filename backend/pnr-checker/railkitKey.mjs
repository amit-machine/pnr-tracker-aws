import {
  GetSecretValueCommand,
  SecretsManagerClient,
} from "@aws-sdk/client-secrets-manager";

// The Railkit API key lives in AWS Secrets Manager (secret name or ARN in the
// RAILKIT_SECRET_ID environment variable). It is fetched once per cold start and
// kept in memory. Never log it.
//
// Transitional fallback: if the secret has no value yet, the old RAILKIT_API_KEY
// environment variable is used. Remove the fallback once the secret is in use.

const client = new SecretsManagerClient({});
let cached;

export async function loadRailkitKey() {
  if (cached) {
    return cached;
  }

  const secretId = process.env.RAILKIT_SECRET_ID;

  if (secretId) {
    try {
      const out = await client.send(
        new GetSecretValueCommand({ SecretId: secretId }),
      );
      const value = (out.SecretString || "").trim();

      if (value) {
        cached = value;
        return cached;
      }
    } catch (err) {
      // Log the error type only, never the response.
      console.error(`Could not read the Railkit secret: ${err?.name}`);
    }
  }

  const fallback = (process.env.RAILKIT_API_KEY || "").trim();

  if (fallback && fallback !== "CHANGE_ME") {
    cached = fallback;
    return cached;
  }

  throw new Error("Railkit API key is not configured");
}
