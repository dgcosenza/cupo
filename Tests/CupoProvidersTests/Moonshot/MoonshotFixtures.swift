/// Fixtures from docs/fixtures/moonshot, embedded verbatim. Every value in them is obviously fake.
enum MoonshotFixtures {
    /// balance.json: a healthy account with available, voucher and cash balance.
    static let balance = #"""
{
  "code": 0,
  "data": {
    "available_balance": 12.34,
    "voucher_balance": 5.00,
    "cash_balance": 7.34
  },
  "scode": 0,
  "status": true
}
"""#

    /// A balance where the available balance is not positive.
    static let depleted = #"""
{
  "code": 0,
  "data": {
    "available_balance": 0.00,
    "voucher_balance": 1.00,
    "cash_balance": 0.00
  },
  "scode": 0,
  "status": true
}
"""#
}
