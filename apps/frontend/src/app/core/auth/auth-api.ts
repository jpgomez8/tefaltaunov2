import { inject, Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, map, switchMap, timeout } from 'rxjs';
import { API_URL } from '../config/api-url';
export interface Usuario {
  id: string;
  nombre_publico: string;
  correo: string;
  estado: string;
}
interface Profile {
  id: string;
  nombre_publico: string;
  email: string;
}
@Injectable({ providedIn: 'root' })
export class AuthApi {
  private readonly http = inject(HttpClient);
  private readonly url = inject(API_URL);
  private csrf() {
    return this.http.get(this.url + '/auth/csrf');
  }
  register(data: {
    nombre_publico: string;
    nombres: string;
    apellidos: string;
    correo: string;
    password: string;
    mayoria_edad: boolean;
  }): Observable<{ usuario: Usuario | null }> {
    return this.csrf().pipe(
      switchMap(() =>
        this.http.post<{ status: string }>(this.url + '/auth/registro', {
          nombres: data.nombres,
          apellidos: data.apellidos,
          nombre_publico: data.nombre_publico,
          email: data.correo,
          password: data.password,
        }),
      ),
      map(() => ({ usuario: null })),
      timeout(15000),
    );
  }
  login(data: { correo: string; password: string }): Observable<{ usuario: Usuario | null }> {
    return this.csrf().pipe(
      switchMap(() =>
        this.http.post(this.url + '/auth/login', { email: data.correo, password: data.password }),
      ),
      switchMap(() => this.me()),
      timeout(15000),
    );
  }
  me() {
    return this.http.get<Profile>(this.url + '/usuarios/me').pipe(
      map((p) => ({ usuario: this.user(p) })),
      timeout(10000),
    );
  }
  logout() {
    return this.csrf().pipe(
      switchMap(() => this.http.post<void>(this.url + '/auth/logout', {})),
      timeout(10000),
    );
  }
  private user(p: Profile): Usuario {
    return { id: p.id, nombre_publico: p.nombre_publico, correo: p.email, estado: 'activo' };
  }
}
