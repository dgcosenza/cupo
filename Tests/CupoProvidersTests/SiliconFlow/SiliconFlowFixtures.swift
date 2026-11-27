/// Fixtures from docs/fixtures/siliconFlow, embedded verbatim. Every value in them is obviously fake.
enum SiliconFlowFixtures {
    /// user-info.json: a normal account with balances.
    static let userInfo = #"""
{
  "code": 20000,
  "message": "Ok",
  "status": true,
  "data": {
    "id": "user_example",
    "name": "example",
    "image": "",
    "email": "user@example.invalid",
    "balance": 8.50,
    "chargeBalance": 10.00,
    "totalBalance": 18.50,
    "status": "normal"
  }
}
"""#

    /// An account whose status is not normal.
    static let abnormalStatus = #"""
{
  "code": 20000,
  "message": "Ok",
  "status": true,
  "data": {
    "id": "user_example",
    "name": "example",
    "balance": 1.00,
    "chargeBalance": 0.00,
    "totalBalance": 1.00,
    "status": "suspended"
  }
}
"""#
}
