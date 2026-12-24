import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { provideRouter, Router } from '@angular/router';
import { RouterTestingHarness } from '@angular/router/testing';
import { routes } from '../../app.routes';
import { API_URL } from '../../core/config/api-url';
import { AuthPage } from './auth-page';

describe('Acceso a Falta Uno', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideRouter(routes),
        provideHttpClient(),
        provideHttpClientTesting(),
        { provide: API_URL, useValue: '/api' },
      ],
    });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());
  async function open(url: string) {
    const harness = await RouterTestingHarness.create();
    const page = await harness.navigateByUrl(url, AuthPage);
    http.expectOne('/api/usuarios/me').flush({}, { status: 401, statusText: 'Unauthorized' });
    harness.detectChanges();
    return { harness, page };
  }
  it('impide registrar sin mayoría de edad y muestra el resultado de la API', async () => {
    const { page, harness } = await open('/registro');
    page.form.patchValue({
      nombres: 'Yerko',
      apellidos: 'Prueba',
      nombre_publico: 'Yerko',
      correo: 'yerko@example.test',
      password: 'Mi frase larga de prueba',
    });
    page.submit();
    http.expectNone('/api/auth/registro');
    page.form.controls.mayoria_edad.setValue(true);
    page.submit();
    http.expectOne('/api/auth/csrf').flush({ status: 'ok' });
    const req = http.expectOne('/api/auth/registro');
    expect(req.request.body.email).toBe('yerko@example.test');
    expect(req.request.body.nombres).toBe('Yerko');
    req.flush({ status: 'registered' });
    harness.detectChanges();
    expect(harness.routeNativeElement?.textContent).toContain('Tu cuenta está creada');
    expect(page.form.controls.password.value).toBe('');
  });
  it('muestra un rechazo de credenciales y permite reintentar', async () => {
    const { page, harness } = await open('/iniciar-sesion');
    page.form.patchValue({ correo: 'yerko@example.test', password: 'incorrecta' });
    page.submit();
    http.expectOne('/api/auth/csrf').flush({ status: 'ok' });
    http
      .expectOne('/api/auth/login')
      .flush(
        { message: 'Correo o contraseña incorrectos.' },
        { status: 401, statusText: 'Unauthorized' },
      );
    expect(page.busy()).toBe(false);
    expect(page.error()).toContain('incorrectos');
    page.submit();
    http.expectOne('/api/auth/csrf').flush({ status: 'ok' });
    http.expectOne('/api/auth/login').flush({ status: 'ok' });
    http
      .expectOne('/api/usuarios/me')
      .flush({ id: '1', nombre_publico: 'Yerko', email: 'yerko@example.test' });
    expect(page.usuario()?.nombre_publico).toBe('Yerko');
    await harness.fixture.whenStable();
    expect(TestBed.inject(Router).url).toBe('/inicio');
    http
      .expectOne('/api/usuarios/me')
      .flush({ id: '1', nombre_publico: 'Yerko', email: 'yerko@example.test' });
    harness.detectChanges();
    expect(harness.routeNativeElement?.textContent).toContain('Hola, Yerko');
    expect(harness.routeNativeElement?.textContent).not.toContain('pendiente de verificación');
  });
});
