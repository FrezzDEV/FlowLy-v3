"""Extract Flutter build defines from Firebase's Android client configuration."""
import json
import os
import sys
from pathlib import Path

PACKAGE = "com.blinkk.flowly"
NAMES = ("API_KEY", "APP_ID", "MESSAGING_SENDER_ID", "PROJECT_ID")


def has_android_signer(raw, sha1):
    if not raw.strip():
        return False
    return any(
        entry.get("client_type") == 1
        and android.get("package_name") == PACKAGE
        and android.get("certificate_hash", "").lower().replace(":", "") == sha1.lower().replace(":", "")
        for client in json.loads(raw)["client"]
        for entry in client.get("oauth_client", [])
        for android in [entry.get("android_info", {})]
    )


def parse_config(env):
    web_id = None
    raw = env.get("GOOGLE_SERVICES_JSON", "").strip()
    if raw:
        data = json.loads(raw)
        if not isinstance(data, dict) or "private_key" in data or data.get("type") == "service_account":
            raise ValueError("Expected Android google-services.json, not a service account")
        info = data["project_info"]
        matches = [
            item for item in data["client"]
            if item.get("client_info", {}).get("android_client_info", {}).get("package_name") == PACKAGE
        ]
        if len(matches) != 1:
            raise ValueError("Expected one Android client for " + PACKAGE)
        client = matches[0]
        web_id = next((entry.get("client_id") for entry in client.get("oauth_client", [])
                       if entry.get("client_type") == 3), None)
        values = [
            client["api_key"][0]["current_key"],
            client["client_info"]["mobilesdk_app_id"],
            info["project_number"],
            info["project_id"],
        ]
    else:
        values = [env.get(key, "") for key in ("FB_KEY", "FB_APP_ID", "FB_SENDER", "FB_PROJECT")]
        if not any(values):
            return {}
    if not all(isinstance(v, str) and v and not any(c.isspace() for c in v) for v in values):
        raise ValueError("Incomplete Firebase configuration")
    _, app_id, sender, _ = values
    if not sender.isdigit() or not app_id.startswith(f"1:{sender}:android:") or app_id.endswith(":"):
        raise ValueError("Firebase Android app and sender do not match")
    config = dict(zip(("FLOWLY_FIREBASE_" + k for k in NAMES), values))
    if web_id:
        if not web_id.endswith(".apps.googleusercontent.com") or any(c.isspace() for c in web_id):
            raise ValueError("Invalid Google web client ID")
        config["FLOWLY_GOOGLE_WEB_CLIENT_ID"] = web_id
    return config


if __name__ == "__main__":
    try:
        config = parse_config(os.environ)
    except json.JSONDecodeError:
        sys.exit("::error::GOOGLE_SERVICES_JSON is not valid JSON. Paste the whole Android file, including braces.")
    except ValueError as exc:
        sys.exit("::error::" + str(exc))
    except (KeyError, TypeError, IndexError, AttributeError):
        sys.exit("::error::Invalid Firebase Android configuration. Check GOOGLE_SERVICES_JSON and package " + PACKAGE)
    if not config and os.getenv("REQUIRE_FIREBASE") == "true":
        sys.exit("::error::Add GOOGLE_SERVICES_JSON in repository Actions secrets first.")
    for value in config.values():
        print("::add-mask::" + value.replace("%", "%25"))
    output = Path(os.environ["RUNNER_TEMP"]) / "flowly-firebase.json"
    output.write_text(json.dumps(config), encoding="utf-8")
    output.chmod(0o600)
    # Derive only the Android client fields the Gradle plugins require.
    if config and os.getenv("GITHUB_ACTIONS") == "true":
        native = Path("android/app/google-services.json")
        native.write_text(json.dumps({
            "project_info": {"project_number": config["FLOWLY_FIREBASE_MESSAGING_SENDER_ID"],
                             "project_id": config["FLOWLY_FIREBASE_PROJECT_ID"]},
            "client": [{"client_info": {"mobilesdk_app_id": config["FLOWLY_FIREBASE_APP_ID"],
                                        "android_client_info": {"package_name": PACKAGE}},
                        "api_key": [{"current_key": config["FLOWLY_FIREBASE_API_KEY"]}]}],
            "configuration_version": "1",
        }), encoding="utf-8")
        native.chmod(0o600)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as report:
        print("Google web client: " + ("present" if "FLOWLY_GOOGLE_WEB_CLIENT_ID" in config else "absent"))
        print("Google web client: " + ("present" if "FLOWLY_GOOGLE_WEB_CLIENT_ID" in config else "absent"), file=report)
        print("Firebase Android configuration: " + ("validated" if config else "absent (guest build)"), file=report)
