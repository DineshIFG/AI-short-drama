import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Google Flow plans (credits per month on top of the free 50 a day).
enum FlowPlan { free, plus, pro, custom }

extension FlowPlanInfo on FlowPlan {
  String get label => switch (this) {
        FlowPlan.free => 'Free (no plan)',
        FlowPlan.plus => 'Google AI Plus',
        FlowPlan.pro => 'Google AI Pro',
        FlowPlan.custom => 'Other / Ultra',
      };

  /// Monthly price in USD (Dec 2026, US). Not credits.
  String get price => switch (this) {
        FlowPlan.free => r'$0',
        FlowPlan.plus => r'$4.99',
        FlowPlan.pro => r'$19.99',
        FlowPlan.custom => '',
      };

  /// Monthly credits included with the plan (Dec 2026). Custom = typed by the user.
  int get monthlyCredits => switch (this) {
        FlowPlan.free => 0,
        FlowPlan.plus => 200,
        FlowPlan.pro => 1000,
        FlowPlan.custom => 0,
      };
}

/// Tracks the Flow credit budget on the phone: plan, and the credits of the clips added this month.
/// It is an estimate (Flow does not report usage to other apps): each clip added counts its shot's credits.
class CreditStore extends ChangeNotifier {
  static const _planKey = 'flow_plan';
  static const _customKey = 'flow_custom_credits';
  static const _dailyKey = 'flow_daily_free';
  static const _usedPrefix = 'flow_used_';

  final SharedPreferences _prefs;

  CreditStore(this._prefs);

  String get _monthKey {
    final now = DateTime.now();
    return '$_usedPrefix${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  FlowPlan get plan => FlowPlan.values.firstWhere((p) => p.name == _prefs.getString(_planKey), orElse: () => FlowPlan.pro);
  int get customMonthly => _prefs.getInt(_customKey) ?? 0;
  bool get dailyFree => _prefs.getBool(_dailyKey) ?? true;
  int get usedThisMonth => _prefs.getInt(_monthKey) ?? 0;

  int get daysInMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month + 1, 0).day;
  }

  int get monthlyBudget => (plan == FlowPlan.custom ? customMonthly : plan.monthlyCredits) + (dailyFree ? 50 * daysInMonth : 0);
  int get remaining => (monthlyBudget - usedThisMonth).clamp(0, 1 << 30);

  Future<void> setPlan(FlowPlan p) async {
    await _prefs.setString(_planKey, p.name);
    notifyListeners();
  }

  Future<void> setCustomMonthly(int credits) async {
    await _prefs.setInt(_customKey, credits);
    notifyListeners();
  }

  Future<void> setDailyFree(bool on) async {
    await _prefs.setBool(_dailyKey, on);
    notifyListeners();
  }

  Future<void> addUsed(int credits) async {
    await _prefs.setInt(_monthKey, usedThisMonth + credits);
    notifyListeners();
  }

  Future<void> resetMonth() async {
    await _prefs.remove(_monthKey);
    notifyListeners();
  }
}
