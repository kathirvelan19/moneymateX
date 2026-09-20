import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../transactions/domain/entities/transaction_entity.dart';
import '../../domain/models/receipt_data.dart';
import '../../domain/models/scanned_upi.dart';

/// MoneyMateX Gemini AI Service
///
/// Architecture contract:
///  - All Gemini API operations are routed exclusively through the Spring Boot backend on Render.
///  - Flutter Web NEVER calls generativelanguage.googleapis.com directly.
///  - Flutter Web NEVER contains, transmits, or receives GEMINI_API_KEY.
///  - GEMINI_API_KEY is stored and used exclusively on the Render backend server.
class GeminiService {
  final Dio _dio;

  GeminiService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: ApiEndpoints.baseUrl,
                connectTimeout: const Duration(seconds: 45),
                receiveTimeout: const Duration(seconds: 45),
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            );

  /// Categorization keywords mapping merchant names and line items to MoneyMateX standard categories
  static const Map<String, List<String>> _categorizationKeywords = {
    'Food & Dining': [
      'swiggy',
      'zomato',
      'restaurant',
      'cafe',
      'food',
      'mcdonald',
      'domino',
      'starbucks',
      'diner',
      'kfc',
      'pizza',
      'bakery',
      'bhojanalaya',
      'canteen',
      'hotel',
      'burger',
      'subway',
      'tea',
      'coffee',
      'juice',
    ],
    'Transport': [
      'uber',
      'ola',
      'rapido',
      'namma yatri',
      'irctc',
      'metro',
      'petrol',
      'fuel',
      'shell',
      'bpcl',
      'hpcl',
      'bus',
      'flight',
      'indigo',
      'redbus',
      'airindia',
      'cab',
      'taxi',
      'transport',
      'railway',
      'parking',
      'toll',
    ],
    'Shopping': [
      'amazon',
      'flipkart',
      'myntra',
      'zara',
      'h&m',
      'uniqlo',
      'trends',
      'croma',
      'd mart',
      'dmart',
      'reliancetrends',
      'shopping',
      'mall',
      'supermarket',
      'mart',
      'store',
      'bazaar',
      'meesho',
      'nykaa',
    ],
    'Bills & Utilities': [
      'electricity',
      'water',
      'gas',
      'broadband',
      'wifi',
      'airtel',
      'jio',
      'vi',
      'bescom',
      'bill',
      'utility',
      'utilities',
      'recharge',
      'tata play',
      'dish tv',
    ],
    'Entertainment': [
      'netflix',
      'spotify',
      'prime',
      'bookmyshow',
      'pvr',
      'inox',
      'hotstar',
      'youtube',
      'entertainment',
      'cinema',
      'theater',
      'game',
      'playstation',
      'xbox',
    ],
    'Health & Wellness': [
      'apollo',
      'pharmeasy',
      'pharmacy',
      'hospital',
      'clinic',
      'lab',
      'health',
      'wellness',
      'medical',
      'chemist',
      'doctor',
      'gym',
      'fitness',
    ],
    'Housing & Rent': [
      'rent',
      'maintenance',
      'housing',
      'society',
      'flat',
      'apartment',
    ],
  };

  /// Auto-detect category based on keyword matching with fallback to suggestion or Uncategorized
  static String autoDetectCategory(String? name, {String? gCategory}) {
    if (name == null || name.trim().isEmpty) {
      if (gCategory != null && gCategory.trim().isNotEmpty && gCategory != 'Uncategorized') {
        return gCategory.trim();
      }
      return 'Uncategorized';
    }

    final lowerName = name.toLowerCase();

    for (final entry in _categorizationKeywords.entries) {
      for (final keyword in entry.value) {
        if (lowerName.contains(keyword)) {
          return entry.key;
        }
      }
    }

    if (gCategory != null && gCategory.trim().isNotEmpty && gCategory != 'Uncategorized' && gCategory != 'Other') {
      return gCategory.trim();
    }

    return 'Uncategorized';
  }

  /// Detect actual MIME type from Data URL header or Base64 signature
  static String detectMimeType(String imageDataUrl) {
    final lower = imageDataUrl.toLowerCase();
    if (lower.contains('image/png')) return 'image/png';
    if (lower.contains('image/webp')) return 'image/webp';
    if (lower.contains('image/gif')) return 'image/gif';
    return 'image/jpeg';
  }

  /// Clean base64 string by removing data URL prefix
  static String extractCleanBase64(String imageDataUrl) {
    if (!imageDataUrl.contains(',')) return imageDataUrl.trim();
    return imageDataUrl.split(',').last.trim();
  }

  /// Defensive JSON parsing to strip markdown fences and decode safely
  static Map<String, dynamic>? parseJsonDefensive(String rawResponseText) {
    try {
      String cleanText = rawResponseText.trim();

      if (cleanText.contains('```')) {
        cleanText = cleanText.replaceAll(RegExp(r'^```[a-zA-Z]*\n?'), '');
        cleanText = cleanText.replaceAll(RegExp(r'\n?```$'), '');
        cleanText = cleanText.replaceAll(RegExp(r'```json'), '');
        cleanText = cleanText.replaceAll(RegExp(r'```'), '');
        cleanText = cleanText.trim();
      }

      final firstBrace = cleanText.indexOf('{');
      final lastBrace = cleanText.lastIndexOf('}');
      if (firstBrace != -1 && lastBrace != -1 && lastBrace > firstBrace) {
        cleanText = cleanText.substring(firstBrace, lastBrace + 1);
      }

      final decoded = jsonDecode(cleanText);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (e) {
      debugPrint('[GEMINI SERVICE ERROR] Defensive JSON parsing failed: $e');
    }
    return null;
  }

  /// A. RECEIPT SCANNER: parseReceipt
  /// Routes exclusively through the Spring Boot backend (/api/v1/ocr/scan-receipt).
  /// Spring Boot calls Gemini with GEMINI_API_KEY and returns structured JSON.
  Future<ReceiptData> parseReceipt(String imageDataUrl) async {
    if (imageDataUrl.isEmpty) {
      return ReceiptData.error('No receipt image selected.');
    }

    try {
      debugPrint('[RECEIPT] Sending receipt image to Spring Boot backend...');
      final response = await _dio.post(
        ApiEndpoints.ocrScan,
        data: {'imageDataUrl': imageDataUrl},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        if (data['isSuccess'] == true) {
          debugPrint('[RECEIPT] Successfully processed via Spring Boot backend');
          final String merchant   = (data['merchant']        ?? '').toString();
          final String amountStr  = (data['amount']          ?? '0').toString();
          final String dateStr    = (data['date']            ?? '').toString();
          final String category   = (data['category']        ?? 'Other').toString();
          final String payment    = (data['payment_method']  ?? 'Unknown').toString();
          final String currency   = (data['currency']        ?? '₹').toString();

          final double totalAmount = double.tryParse(
            amountStr.replaceAll(RegExp(r'[^\d.]'), ''),
          ) ?? 0.0;

          final DateTime? parsedDate = DateTime.tryParse(dateStr);
          final detectedCategory = autoDetectCategory(merchant, gCategory: category);

          return ReceiptData(
            merchantName: merchant.isNotEmpty ? merchant : 'Receipt Expense',
            date: parsedDate ?? DateTime.now(),
            dateString: dateStr,
            totalAmount: totalAmount,
            currency: currency,
            paymentMethod: payment,
            suggestedCategory: detectedCategory,
            isSuccess: true,
            imageDataUrl: imageDataUrl,
          );
        } else {
          final errorMsg = data['errorMessage']?.toString() ?? 'Receipt extraction failed.';
          return ReceiptData.error(errorMsg);
        }
      }
      return ReceiptData.error('Unexpected response from receipt service.');
    } on DioException catch (e) {
      debugPrint('[RECEIPT] Backend call failed: ${e.type} - ${e.message}');
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError) {
        return ReceiptData.error(
          'Receipt extraction service is starting up (Render cold start). Please wait 30 seconds and try again.',
        );
      }
      return ReceiptData.error('Could not reach receipt extraction service. Check your connection.');
    } catch (e) {
      debugPrint('[RECEIPT] Unexpected error: $e');
      return ReceiptData.error('An error occurred during receipt processing.');
    }
  }

  /// B. UPI SCREENSHOT SCANNER: parseUpiScreenshot
  /// Routes through Spring Boot backend (/api/v1/ocr/scan-receipt).
  Future<ScannedUPI> parseUpiScreenshot(String imageDataUrl) async {
    if (imageDataUrl.isEmpty) {
      return ScannedUPI.error('No UPI screenshot selected.');
    }

    try {
      debugPrint('[UPI SCANNER] Sending UPI screenshot to Spring Boot backend...');
      final response = await _dio.post(
        ApiEndpoints.ocrScan,
        data: {'imageDataUrl': imageDataUrl},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        if (data['isSuccess'] == true) {
          final String receiver   = (data['merchant']        ?? 'UPI Merchant').toString();
          final String amountStr  = (data['amount']          ?? '0').toString();
          final String dateStr    = (data['date']            ?? '').toString();
          final String category   = (data['category']        ?? 'Food & Dining').toString();

          final double totalAmount = double.tryParse(
            amountStr.replaceAll(RegExp(r'[^\d.]'), ''),
          ) ?? 0.0;

          final now = DateTime.now();
          final DateTime? parsedDate = DateTime.tryParse(dateStr);
          final detectedCategory = autoDetectCategory(receiver, gCategory: category);

          return ScannedUPI(
            paidAmount: totalAmount,
            receiverName: receiver,
            dateTime: parsedDate ?? now,
            dateTimeString: dateStr.isNotEmpty ? dateStr : '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
            transactionId: (data['ticket_no'] ?? '').toString(),
            suggestedCategory: detectedCategory,
            isSuccess: true,
            imageDataUrl: imageDataUrl,
          );
        }
      }
      return ScannedUPI.error('Could not extract UPI screenshot details.');
    } on DioException catch (e) {
      debugPrint('[UPI SCANNER] Network error: ${e.type} - ${e.message}');
      return ScannedUPI.error('Could not reach backend service. Please check connection.');
    } catch (e) {
      debugPrint('[UPI SCANNER] Unexpected error: $e');
      return ScannedUPI.error('Error processing UPI screenshot.');
    }
  }

  /// C. SPENDING INSIGHTS: getSpendingInsights(expenses)
  /// Deterministic financial analysis of expenses without client-side API keys.
  Future<List<String>> getSpendingInsights(List<TransactionItem> expenses) async {
    if (expenses.isEmpty) {
      return [
        'No transactions logged yet. Add your daily expenses to unlock MoneyMateX AI insights.'
      ];
    }
    return _generateFallbackInsights(expenses);
  }

  /// D. K2I AI ADVISORY CHAT ENGINE: generateChatResponse(prompt, contextData)
  /// Routes through Spring Boot backend (/api/v1/ai/chat).
  /// Falls back to local deterministic K2i NLP engine if backend is temporarily unreachable.
  Future<String> generateChatResponse({
    required String prompt,
    Map<String, dynamic>? contextData,
  }) async {
    final String financialContext = contextData?['financialContext']?.toString() ?? '';

    try {
      final response = await _dio.post(
        ApiEndpoints.aiChat,
        data: {'prompt': prompt},
      );

      if (response.statusCode == 200 && response.data != null) {
        final text = response.data['response'];
        if (text != null && text.toString().trim().isNotEmpty) {
          return text.toString().trim();
        }
      }
    } catch (e) {
      debugPrint('[GEMINI SERVICE] Backend AI chat unreachable, using local K2i engine: $e');
    }

    // Fallback Smart K2i AI NLP Response Generator if network/backend is unreachable
    return _generateFallbackChatResponse(prompt, financialContext);
  }

  /// Generate safe, factual insights based on actual logged expenses
  static List<String> _generateFallbackInsights(List<TransactionItem> expenses) {
    if (expenses.isEmpty) return [];

    final Map<String, double> categoryTotals = {};
    double totalSpent = 0;

    for (final e in expenses) {
      if (e.isExpense) {
        categoryTotals[e.category] = (categoryTotals[e.category] ?? 0) + e.amount;
        totalSpent += e.amount;
      }
    }

    if (categoryTotals.isEmpty) {
      return ['Keep recording your daily expenses to unlock MoneyMateX AI insights.'];
    }

    String topCategory = categoryTotals.keys.first;
    double maxAmount = categoryTotals[topCategory]!;

    categoryTotals.forEach((cat, amt) {
      if (amt > maxAmount) {
        maxAmount = amt;
        topCategory = cat;
      }
    });

    final pct = totalSpent > 0 ? ((maxAmount / totalSpent) * 100).toStringAsFixed(0) : '0';

    return [
      'Your largest spending category is $topCategory, accounting for $pct% of total logged expenses.',
      'Total logged spending stands at ₹${totalSpent.toStringAsFixed(2)} across ${expenses.length} transactions.',
    ];
  }

  /// Intelligent K2i AI Local Response Engine - Standardized 3-Section Format
  static String _generateFallbackChatResponse(String prompt, String contextText) {
    final lower = prompt.toLowerCase();

    // 0. Buddy / AI Financial Companion Queries
    if (lower.contains('buddy') || lower.contains('partner') || lower.contains('companion')) {
      return '''📌 SUMMARY
K2i AI is your official AI Financial Buddy & Accountability Companion inside MoneyMateX.

📊 BREAKDOWN & DETAILS
• Stay Accountable: Automatically monitors your monthly budget limits and category targets.
• Real-time Tracking: Calculates net cash flow, savings rate, and total wallet balance.
• Health Score Coaching: Analyzes your Financial Health Score (0-100) and gives tailored advice.
• Smart OCR & UPI Scanning: Extracts data from receipts & GPay/PhonePe screenshots in seconds.

💡 RECOMMENDED ACTION
Ask K2i any question about your spending, or visit Budgets & Savings to set up your target goals!''';
    }

    // 1. Personal Financial Data Queries
    if (lower.contains('balance') || lower.contains('money') || lower.contains('account') || lower.contains('wallet')) {
      if (contextText.contains('Total Wallet Balance:')) {
        final match = RegExp(r'Total Wallet Balance:\s*(₹[0-9,]+.+)').firstMatch(contextText);
        if (match != null) {
          return '''📌 SUMMARY
Your total available wallet balance is ${match.group(1)}.

📊 BREAKDOWN & DETAILS
• Calculated live across all your linked accounts and wallets in MoneyMateX.
• Automatically updates as you record income, expenses, or transfers.

💡 RECOMMENDED ACTION
Tap the Accounts tab on the main navigation bar to review individual wallet balances or add a new bank account!''';
        }
      }
      return '''📌 SUMMARY
Your wallet balance updates automatically when transactions are logged in MoneyMateX.

📊 BREAKDOWN & DETAILS
• Multi-wallet tracking supports Bank Accounts, Cash Wallets, Credit Cards, and Digital UPI Wallets.
• Total balance reflects your real net liquid funds.

💡 RECOMMENDED ACTION
Go to the Accounts tab to view or create your account balances!''';
    }

    if (lower.contains('expense') || lower.contains('spend') || lower.contains('spent') || lower.contains('cost') || lower.contains('outflow')) {
      if (contextText.contains('Total Expenses:')) {
        final match = RegExp(r'Total Expenses:\s*(₹[0-9,]+)').firstMatch(contextText);
        final topCat = RegExp(r'Top Expense Categories:\s*\n\s*\* ([^:]+:\s*₹[0-9,]+)').firstMatch(contextText);
        String details = '• Total Monthly Outflow: ${match?.group(1) ?? "₹0"}\n';
        if (topCat != null) {
          details += '• Top Spending Category: ${topCat.group(1)}\n';
        }
        details += '• Category Tracking: Automatically grouped by Food, Transport, Shopping, Utilities, etc.';
        return '''📌 SUMMARY
Your recorded monthly spending stands at ${match?.group(1) ?? "₹0"}.

📊 BREAKDOWN & DETAILS
$details

💡 RECOMMENDED ACTION
Check the Analytics section in Dashboard to see category charts and set spending limits!''';
      }
      return '''📌 SUMMARY
Track all your daily expenses seamlessly in MoneyMateX.

📊 BREAKDOWN & DETAILS
• View detailed category breakdowns (Food & Dining, Transport, Shopping, Bills & Utilities).
• Scan paper receipts or UPI payment screenshots for instant expense logging.

💡 RECOMMENDED ACTION
Open the Analytics tab to view your spending breakdown charts!''';
    }

    if (lower.contains('income') || lower.contains('earn') || lower.contains('salary') || lower.contains('inflow')) {
      if (contextText.contains('Total Income:')) {
        final match = RegExp(r'Total Income:\s*(₹[0-9,]+)').firstMatch(contextText);
        final net = RegExp(r'Net Cash Flow:\s*(₹[0-9,]+)').firstMatch(contextText);
        return '''📌 SUMMARY
Your total monthly recorded income is ${match?.group(1) ?? "₹0"}.

📊 BREAKDOWN & DETAILS
• Total Inflow: ${match?.group(1) ?? "₹0"}
• Net Cash Flow (Income - Expenses): ${net?.group(1) ?? "₹0"}
• Net surplus is ready to be allocated toward your active savings goals.

💡 RECOMMENDED ACTION
Log new salary or income sources by tapping '+' on the bottom navigation bar!''';
      }
      return '''📌 SUMMARY
Monitor your total income and net cash flow in real-time.

📊 BREAKDOWN & DETAILS
• Log salary, freelance income, investments, or passive income streams.
• Automatically computes your savings capacity for each month.

💡 RECOMMENDED ACTION
Add your monthly income in MoneyMateX to unlock accurate savings rate insights!''';
    }

    if (lower.contains('health') || lower.contains('score') || lower.contains('rate')) {
      if (contextText.contains('Financial Health Score:')) {
        final scoreMatch = RegExp(r'Financial Health Score:\s*([0-9]+\/[0-9]+)').firstMatch(contextText);
        final savingsMatch = RegExp(r'Savings Rate:\s*([0-9\.]+)%').firstMatch(contextText);
        return '''📌 SUMMARY
Your current Financial Health Score is ${scoreMatch?.group(1) ?? "N/A"}.

📊 BREAKDOWN & DETAILS
• Current Savings Rate: ${savingsMatch?.group(1) ?? "0"}% of total monthly income.
• Health Score Factors: Savings Rate (40 points), Budget Adherence (30 points), and Savings Goal Progress (30 points).

💡 RECOMMENDED ACTION
Navigate to AI Assistant -> Financial Health to see full diagnostic metrics and custom action plans!''';
      }
      return '''📌 SUMMARY
MoneyMateX calculates your Financial Health Score on a 0 to 100 scale.

📊 BREAKDOWN & DETAILS
• Savings Rate (40% Weightage): Portion of income saved.
• Budget Adherence (30% Weightage): Staying below category ceilings.
• Savings Goal Progress (30% Weightage): Reaching target completion dates.

💡 RECOMMENDED ACTION
Keep your expenses within category budgets to maximize your Financial Health Score!''';
    }

    // Default financial guidance
    return '''📌 SUMMARY
K2i Financial Intelligence Assistant is here to help you budget, save, and grow your wealth.

📊 BREAKDOWN & DETAILS
• Ask about your current wallet balances, monthly spending, or income.
• Scan receipts and UPI transaction screenshots for instant tracking.
• Get actionable financial advice based on the 50/30/20 budgeting rule.

💡 RECOMMENDED ACTION
Try asking: "How much did I spend this month?" or "What is my largest expense category?"''';
  }
}
