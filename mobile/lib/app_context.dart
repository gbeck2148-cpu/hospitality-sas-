import 'package:flutter/material.dart';

import 'data/hospitality_api.dart';

final HospitalityApi hospitalityApi = HospitalityApi();

const Color enamel = Color(0xFF142B43);
const Color indigo = Color(0xFF4968BB);
const Color teal = Color(0xFF2D9A8D);
const Color amber = Color(0xFFE6B642);
const Color ground = Color(0xFFF4F6FB);
const Color ink = Color(0xFF202B40);
const Color line = Color(0xFFDDE2EC);

class MobileSession {
  const MobileSession({
    required this.principal,
    required this.tenant,
    required this.email,
  });

  final ApiPrincipal principal;
  final String tenant;
  final String email;
}
