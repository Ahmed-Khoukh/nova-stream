import 'package:equatable/equatable.dart';
import '../domain/models/playlist_source.dart';

sealed class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => [];
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthLoading extends AuthState {
  final String statusMessage;

  const AuthLoading({this.statusMessage = 'Connecting...'});

  @override
  List<Object?> get props => [statusMessage];
}

class AuthSuccess extends AuthState {
  final PlaylistSource source;

  const AuthSuccess(this.source);

  @override
  List<Object?> get props => [source];
}

class AuthFailure extends AuthState {
  final String errorMessage;

  const AuthFailure(this.errorMessage);

  @override
  List<Object?> get props => [errorMessage];
}
