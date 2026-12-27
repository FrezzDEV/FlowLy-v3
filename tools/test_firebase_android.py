import json
import unittest

from firebase_android import PACKAGE, parse_config


def fixture(package=PACKAGE):
    return {
        "project_info": {"project_number": "123", "project_id": "demo"},
        "client": [{
            "client_info": {
                "android_client_info": {"package_name": package},
                "mobilesdk_app_id": "1:123:android:abc",
            },
            "api_key": [{"current_key": "sample"}],
        }],
    }


class ConfigTest(unittest.TestCase):
    def test_selects_correct_package(self):
        data = fixture()
        other = fixture("another.app")["client"][0]
        other["api_key"] = []
        data["client"].insert(0, other)
        self.assertEqual(parse_config({"GOOGLE_SERVICES_JSON": json.dumps(data)}), {
            "FLOWLY_FIREBASE_APP_ID": "1:123:android:abc",
            "FLOWLY_FIREBASE_API_KEY": "sample",
            "FLOWLY_FIREBASE_MESSAGING_SENDER_ID": "123",
            "FLOWLY_FIREBASE_PROJECT_ID": "demo",
        })

    def test_rejects_incompatible_config(self):
        mismatch = fixture()
        mismatch["project_info"]["project_number"] = "456"
        for item in (fixture("wrong.app"), mismatch, {"type": "service_account"}):
            with self.assertRaises(ValueError):
                parse_config({"GOOGLE_SERVICES_JSON": json.dumps(item)})

    def test_guest_and_legacy(self):
        self.assertEqual(parse_config({}), {})
        with self.assertRaises(ValueError):
            parse_config({"FB_KEY": "incomplete"})
        config = parse_config(dict(FB_KEY="sample", FB_PROJECT="demo", FB_SENDER="123",
                                   FB_APP_ID="1:123:android:abc"))
        self.assertEqual(config["FLOWLY_FIREBASE_PROJECT_ID"], "demo")
