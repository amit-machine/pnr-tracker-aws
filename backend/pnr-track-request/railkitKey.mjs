import {
  GetSecretValueCommand,
  SecretsManagerClient,
} from "@aws-sdk/client-secrets-manager";

// The Railkit API key lives in AWS Secrets Manager (secret name or ARN in the
// RAILKIT_SECRET_ID environment variable). It is fetched once per cold start and
// kept in memory. Never log it or put it in an environment variable.

const client = new SecretsManagerClient({});
let cached;

export async function loadRailkitKey() {
  if (cached) {
    return cached;
  }

  const secretId = process.env.RAILKIT_SECRET_ID;

  if (!secretId) {
    throw new Error("RAILKIT_SECRET_ID is not set");
  }

  try {
    const out = await client.send(
      new GetSecretValueCommand({ SecretId: secretId }),
    );
    const value = (out.SecretString || "").trim();

    if (!value) {
      throw new Error("The Railkit secret has no value");
    }

    cached = value;
    return cached;
  } catch (err) {
    // Log the error type only, never the response.
    console.error(`Could not read the Railkit secret: ${err?.name}`);
    throw err;
  }
}
