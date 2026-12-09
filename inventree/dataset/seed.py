"""The demo's own setup on top of InvenTree's demo dataset.

Run inside InvenTree's Django shell by load-dataset.sh. It turns the plugin on, creates one user
per role and sets minimum stock levels, which the dataset leaves at zero. The part ids are those
of the pinned dataset.
"""

from common.models import InvenTreeSetting
from django.contrib.auth.models import Group, User
from part.models import Part
from plugin.models import PluginConfig
from users.models import RuleSet, UserProfile

# Everyone in a demo group may look at what the assistant's read tools look at.
VIEW = (
    "part_category",
    "part",
    "bom",
    "stock_location",
    "stock",
    "build",
    "purchase_order",
    "pricing",
)
# What each group may change, which InvenTree enforces on every call whatever the assistant offers.
# Deleting a purchase order is what undoes an order whose lines InvenTree refused.
CHANGE = {
    "viewer": {},
    "purchaser": {"purchase_order": ("add", "change", "delete"), "stock": ("add", "change")},
    "planner": {"build": ("add", "change"), "stock": ("add", "change")},
}
# The demo logins, printed by run.sh. They are public, so every port is bound to localhost.
PASSWORDS = {
    "viewer": "viewer-demo-1",
    "purchaser": "purchaser-demo-1",
    "planner": "planner-demo-1",
    "admin": "admin-demo-1",
}
NAMES = {
    "viewer": ("Vera", "Viewer"),
    "purchaser": ("Pat", "Purchaser"),
    "planner": ("Robin", "Planner"),
}
# part id -> minimum stock. All but C_100pF_0805 hold less in total, so they are "low stock".
MINIMUM_STOCK = {
    7: 2000,  # R_220R_0402_1%
    35: 2000,  # R_47K_0603_1%
    51: 1000,  # C_100pF_0805
    52: 1000,  # C_100nF_0402
    53: 2000,  # C_1uF_0402
    75: 100,  # Pink Widget
    96: 20,  # Round Top
    895: 10,  # Silicon Wire 10AWG Red
}


def setting(key, value):
    """Set one of InvenTree's global settings."""
    InvenTreeSetting.set_setting(key, value, None)


setting("ENABLE_PLUGINS_URL", True)
setting("INVENTREE_INSTANCE", "Brightforge Electronics")
setting("LOGIN_ENFORCE_MFA", False)
PluginConfig.objects.update_or_create(
    key="ai-assistant", defaults={"name": "AIAssistant", "active": True}
)

# The dataset's own users have published passwords and no part in this demo.
User.objects.exclude(username="admin").update(is_active=False)

for role, changes in CHANGE.items():
    group, _ = Group.objects.get_or_create(name=role)
    for ruleset in VIEW:
        allowed = changes.get(ruleset, ())
        rule, _ = RuleSet.objects.get_or_create(group=group, name=ruleset)
        rule.can_view = True
        rule.can_add = "add" in allowed
        rule.can_change = "change" in allowed
        rule.can_delete = "delete" in allowed
        rule.save()
    group.save()  # InvenTree turns the rule sets into permissions when the group is saved

    user, _ = User.objects.get_or_create(username=role)
    user.first_name, user.last_name = NAMES[role]
    user.email = f"{role}@brightforge.example"
    user.is_active = True
    user.set_password(PASSWORDS[role])
    user.save()
    UserProfile.objects.get_or_create(user=user)  # the dataset import creates no profiles
    user.groups.set([group])

admin = User.objects.get(username="admin")
UserProfile.objects.get_or_create(user=admin)
admin.set_password(PASSWORDS["admin"])
admin.save()

for part_id, minimum in MINIMUM_STOCK.items():
    part = Part.objects.get(pk=part_id)
    part.minimum_stock = minimum
    part.save()

print("demo setup applied")
