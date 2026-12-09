from app import money


def test_split_equal_adds_up():
    s = money.split_equal(100, ["a", "b", "c"])
    assert round(sum(s.values()), 2) == 100
    assert s["a"] == 33.34 and s["c"] == 33.33


def test_balances_and_settle():
    expenses = [
        ("a", 300, money.split_equal(300, ["a", "b", "c"])),
        ("b", 60, money.split_equal(60, ["a", "b", "c"])),
    ]
    net = money.balances(expenses)
    assert net == {"a": 180.0, "b": -60.0, "c": -120.0}
    transfers = money.settle(net)
    assert transfers == [{"from": "c", "to": "a", "amount": 120.0}, {"from": "b", "to": "a", "amount": 60.0}]


def test_settle_nothing_owed():
    assert money.settle({"a": 0.0, "b": 0.004}) == []
