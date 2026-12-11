import 'dart:async';

import 'package:flutter/material.dart';

/// Simulated incoming call. No real call is made and no real contact is used.
class FakeCallScreen extends StatefulWidget {
  const FakeCallScreen({super.key});

  @override
  State<FakeCallScreen> createState() => _FakeCallScreenState();
}

class _FakeCallScreenState extends State<FakeCallScreen> {
  bool _answered = false;
  bool _muted = false;
  int _seconds = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _answer() {
    setState(() {
      _answered = true;
      _seconds = 0;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds += 1);
    });
  }

  void _end() {
    _timer?.cancel();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = (_seconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_seconds % 60).toString().padLeft(2, '0');

    return Scaffold(
      backgroundColor: const Color(0xFF10221F),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.theater_comedy_outlined,
                      size: 16, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text(
                    'Simulated call · not a real call',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            ),
            const Spacer(),
            const CircleAvatar(
              radius: 48,
              backgroundColor: Colors.white24,
              child: Icon(Icons.person_outline, size: 48, color: Colors.white),
            ),
            const SizedBox(height: 18),
            Text(
              'Nexus Safe (simulation)',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _answered ? 'Call in progress $minutes:$seconds' : 'Incoming call…',
              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36),
              child: Text(
                'This screen is a decoy to help you leave an uncomfortable '
                'situation. It does not call, ring or message anyone.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54),
              ),
            ),
            const Spacer(),
            if (_answered)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _ActionButton(
                    icon: _muted ? Icons.mic_off : Icons.mic,
                    label: 'Mute',
                    onTap: () => setState(() => _muted = !_muted),
                  ),
                  const SizedBox(width: 28),
                  _ActionButton(
                    icon: Icons.speaker_notes_outlined,
                    label: 'Hold',
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Simulation only. No audio is used.'),
                        ),
                      );
                    },
                  ),
                ],
              )
            else
              _ActionButton(
                icon: Icons.call,
                label: 'Answer',
                color: const Color(0xFF2E7D32),
                onTap: _answer,
              ),
            const SizedBox(height: 36),
            _ActionButton(
              icon: Icons.call_end,
              label: _answered ? 'End call' : 'Decline',
              color: const Color(0xFFB3261E),
              onTap: _end,
            ),
            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkResponse(
            onTap: onTap,
            radius: 44,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: color ?? Colors.white24,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: 30),
            ),
          ),
          const SizedBox(height: 8),
          Text(label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: Colors.white)),
        ],
      ),
    );
  }
}
