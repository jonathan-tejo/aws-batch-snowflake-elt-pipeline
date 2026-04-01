# aws-batch-snowflake-elt-pipeline

> Plataforma ELT de extremo a extremo para análisis de e-commerce usando AWS Batch, Snowflake, dbt, Spring Batch y Terraform.

---

## Descripción general

Este proyecto implementa un pipeline ELT de nivel productivo que ingesta datos de e-commerce (pedidos, clientes, productos) desde APIs externas, los procesa a través de una arquitectura de tres capas (Raw → Refine → Consumer) y expone modelos analíticos en Snowflake para consumo por herramientas de BI.

**Qué demuestra este proyecto:**
- Ingesta batch de datos con carga incremental (Spring Batch)
- Orquestación de jobs en la nube con AWS Batch + Docker
- Modelado analítico con dbt (staging → intermediate → marts)
- Infraestructura como Código con Terraform (modular y reutilizable)
- Control de calidad de datos en cada capa

---

## Arquitectura

```
┌─────────────────────────────────────────────────────────────────┐
│                      FUENTES DE DATOS                           │
│       REST API (Pedidos) │ CSV (Productos) │ API (Clientes)     │
└──────────────┬────────────┴────────────────┴────────────────────┘
               │
               ▼
┌─────────────────────────────────────────────────────────────────┐
│                     CAPA DE INGESTA                             │
│                    Spring Batch (Java)                          │
│   - Carga incremental via watermark (last_updated_at)          │
│   - Validación de esquema en lectura                            │
│   - Lógica de reintento (3 intentos, backoff exponencial)      │
│   - Salida particionada: s3://raw/orders/year=*/month=*/day=*/ │
└──────────────────────────┬──────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────────┐
│                    CAPA RAW EN S3                               │
│   s3://{proyecto}-raw/                                         │
│   ├── orders/year=YYYY/month=MM/day=DD/                        │
│   ├── customers/year=YYYY/month=MM/day=DD/                     │
│   └── products/year=YYYY/month=MM/day=DD/                      │
└──────────────────────────┬──────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────────┐
│                   CAPA DE PROCESAMIENTO                         │
│                  AWS Batch (Python + Docker)                    │
│   - Limpieza de datos (nulos, tipos, deduplicación)            │
│   - Normalización (monedas, fechas, formatos de teléfono)      │
│   - Verificaciones de integridad referencial                   │
│   - Salida: Parquet con compresión Snappy                      │
└──────────────────────────┬──────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────────┐
│                   CAPA REFINE EN S3                             │
│   s3://{proyecto}-refine/                                      │
│   ├── orders/year=YYYY/month=MM/day=DD/                        │
│   ├── customers/                                               │
│   └── products/                                                │
└──────────────────────────┬──────────────────────────────────────┘
                           │  (Snowflake COPY INTO via External Stage)
                           ▼
┌─────────────────────────────────────────────────────────────────┐
│                       SNOWFLAKE                                 │
│   ┌─────────────────────────────────────────────────────────┐  │
│   │  RAW_DB → modelos de staging dbt (stg_*)                │  │
│   ├─────────────────────────────────────────────────────────┤  │
│   │  ANALYTICS_DB.intermediate (int_*)                      │  │
│   ├─────────────────────────────────────────────────────────┤  │
│   │  ANALYTICS_DB.marts (fct_*, dim_*, mart_*)              │  │
│   └─────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

### Flujo de ejecución del pipeline

```
1. [Spring Batch]  Leer API → Validar → Escribir JSON → s3://raw/
2. [AWS Batch]     Leer s3://raw/ → Limpiar → Enriquecer → Escribir Parquet → s3://refine/
3. [Snowflake]     COPY INTO tablas raw desde external stage
4. [dbt run]       raw → staging → intermediate → marts
5. [dbt test]      Validar calidad de datos en todos los modelos
```

---

## Stack tecnológico

| Capa | Tecnología | Justificación |
|---|---|---|
| Ingesta | Spring Batch 5 | Framework batch consolidado; semánticas nativas de reintento, salto y reinicio |
| Ejecución de jobs | AWS Batch | Escalado de cómputo gestionado; sin mantenimiento de clústeres; integración nativa con ECR |
| Registro de contenedores | Amazon ECR | Integración estrecha con IAM; sin complejidad de autenticación frente a Docker Hub en producción |
| Almacenamiento Raw/Refine | Amazon S3 | Almacén de objetos duradero y económico; soporte nativo de external stage en Snowflake |
| Data Warehouse | Snowflake | Separación de cómputo y almacenamiento; clonado zero-copy para pruebas; soporte nativo de datos semi-estructurados |
| Transformación | dbt Core | Transformaciones SQL versionadas; grafo de linaje; testing integrado |
| IaC | Terraform | Portabilidad multi-cloud; proveedor maduro de Snowflake; composición modular |
| Entorno de contenedores | Docker | Entornos reproducibles; portable entre local y AWS Batch |

**¿Por qué AWS Batch en lugar de Glue o EMR?**
- Glue: Mayor costo para cargas de trabajo que no usan Spark; entorno de ejecución muy opinionado
- EMR: Sobredimensionado para cargas diarias a escala de GB; alta latencia de inicio de clúster
- AWS Batch: Pago por segundo con Fargate; nativo en contenedores; sin lock-in de framework

---

## Estructura del repositorio

```
aws-batch-snowflake-elt-pipeline/
│
├── terraform/                          # Infraestructura como Código
│   ├── modules/
│   │   ├── s3/                        # Buckets S3 (raw, refine)
│   │   ├── batch/                     # Entorno de cómputo, cola y definición de jobs en AWS Batch
│   │   ├── ecr/                       # Repositorios ECR
│   │   ├── iam/                       # Roles y políticas IAM
│   │   └── snowflake_stage/           # External stage de Snowflake + integración de almacenamiento
│   ├── environments/
│   │   └── prod/                      # Composición del entorno de producción
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
├── spring-batch-app/                   # Servicio de ingesta en Java
│   ├── src/main/java/com/dataplatform/ingestion/
│   │   ├── config/                    # Configuración del job batch
│   │   ├── job/                       # Beans del job y definiciones de steps
│   │   ├── model/                     # Modelos de dominio
│   │   ├── reader/                    # ItemReaders (API, CSV)
│   │   ├── processor/                 # ItemProcessors (validación)
│   │   └── writer/                    # ItemWriters (S3)
│   ├── src/main/resources/
│   │   └── application.yml
│   ├── pom.xml
│   └── Dockerfile
│
├── batch-processor/                    # Job de procesamiento en Python (AWS Batch)
│   ├── src/
│   │   ├── processor.py               # Punto de entrada principal
│   │   ├── cleaners.py                # Funciones de limpieza de datos
│   │   ├── loaders.py                 # Helpers de lectura/escritura en S3
│   │   └── metrics.py                 # Logging de métricas de ejecución
│   ├── Dockerfile
│   └── requirements.txt
│
├── dbt/                               # Proyecto dbt
│   ├── models/
│   │   ├── staging/                   # Modelos alineados a la fuente (1:1 con tablas raw)
│   │   ├── intermediate/              # Ensamblaje de lógica de negocio
│   │   └── marts/                     # Tablas fact/dim/mart orientadas al consumidor
│   ├── tests/                         # Tests genéricos personalizados
│   ├── macros/                        # Macros SQL reutilizables
│   ├── dbt_project.yml
│   └── profiles.yml.example
│
├── scripts/
│   ├── bootstrap.sh                   # Configuración inicial del entorno
│   ├── deploy.sh                      # Despliegue completo de infraestructura
│   ├── run_pipeline.sh                # Ejecución manual del pipeline
│   └── setup_snowflake.sql            # DDL de configuración en Snowflake
│
└── docs/
    ├── architecture.md                # Decisiones de arquitectura detalladas
    ├── data-model.md                  # Definiciones de entidades, claves y linaje
    └── runbook.md                     # Manual operativo
```

---

## Modelo de datos

### Entidades fuente

| Entidad | Fuente | Estrategia de carga | Granularidad |
|---|---|---|---|
| orders | REST API | Incremental (updated_at) | order_id |
| order_items | REST API (anidado) | Incremental (order updated_at) | order_id + product_id |
| customers | REST API | Incremental (updated_at) | customer_id |
| products | Archivo CSV | Carga completa (semanal) | product_id |

### Capas de modelos dbt

```
staging/
  stg_orders.sql            → pedidos limpios desde raw
  stg_order_items.sql       → líneas de pedido expandidas
  stg_customers.sql         → registros de clientes limpios
  stg_products.sql          → catálogo de productos limpio

intermediate/
  int_orders_enriched.sql   → pedidos unidos con cliente + lógica de estados
  int_order_items_priced.sql → líneas de pedido con precio vigente aplicado

marts/
  fct_orders.sql             → tabla de hechos de pedidos (granularidad: order_id)
  dim_customers.sql          → dimensión de clientes (SCD Tipo 1)
  dim_products.sql           → dimensión de productos
  mart_sales_daily.sql       → KPIs agregados de ventas diarias
  mart_customer_ltv.sql      → métricas de valor de vida del cliente
```

---

## Requisitos previos

```
- AWS CLI configurado (aws configure)
- Terraform >= 1.5.0
- Docker Desktop
- Java 17 + Maven 3.9
- Python 3.11
- dbt-snowflake >= 1.7.0
- Cuenta Snowflake (la versión de prueba funciona)
```

---

## Guía de despliegue

### Paso 1 — Configurar el entorno

```bash
cp .env.example .env
# Completar: AWS_ACCOUNT_ID, SNOWFLAKE_ACCOUNT, SNOWFLAKE_PASSWORD, etc.

./scripts/bootstrap.sh
```

### Paso 2 — Desplegar la infraestructura

```bash
cd terraform/environments/prod

terraform init
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

Recursos creados: 2 buckets S3, repositorios ECR, entorno de cómputo AWS Batch + cola + definiciones de jobs, roles IAM, external stage en Snowflake.

### Paso 3 — Construir y publicar imágenes Docker

```bash
# Login en ECR
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com

# Imagen de ingesta Spring Batch
cd spring-batch-app
docker build -t ecommerce-ingestion:latest .
docker tag ecommerce-ingestion:latest \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-ingestion:latest
docker push ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-ingestion:latest

# Imagen del procesador batch
cd ../batch-processor
docker build -t ecommerce-processor:latest .
docker tag ecommerce-processor:latest \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-processor:latest
docker push ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-processor:latest
```

### Paso 4 — Configurar el esquema en Snowflake

```bash
snowsql -a ${SNOWFLAKE_ACCOUNT} -u ${SNOWFLAKE_USER} \
  -f scripts/setup_snowflake.sql
```

### Paso 5 — Ejecutar el pipeline

```bash
# Pipeline completo (ingesta → procesamiento → transformación)
./scripts/run_pipeline.sh --date 2024-01-15

# Etapas individuales
./scripts/run_pipeline.sh --stage ingest --date 2024-01-15
./scripts/run_pipeline.sh --stage process --date 2024-01-15
./scripts/run_pipeline.sh --stage transform --date 2024-01-15
```

### Paso 6 — Ejecutar dbt

```bash
cd dbt
cp profiles.yml.example profiles.yml
# Editar profiles.yml con las credenciales de Snowflake

dbt deps
dbt run --select staging
dbt run --select intermediate
dbt run --select marts
dbt test
dbt docs generate && dbt docs serve
```

---

## Ejecución local (desarrollo)

```bash
# Ejecutar Spring Batch localmente (lee de API mock, escribe en /tmp local)
cd spring-batch-app
mvn spring-boot:run -Dspring-boot.run.profiles=local

# Ejecutar el procesador batch localmente (lee de fixtures locales)
cd batch-processor
pip install -r requirements.txt
python src/processor.py --source local --date 2024-01-15

# Ejecutar dbt contra el target de desarrollo
cd dbt
dbt run --target dev
dbt test --target dev
```

---

## Decisiones técnicas y compromisos

### Estrategia de carga incremental
Incremental basada en watermark (`updated_at >= last_run_timestamp`) en lugar de CDC porque:
- La API fuente soporta filtrado por `updated_at`
- CDC (Debezium) requeriría acceso a la BD fuente que no está disponible
- Compromiso aceptado: actualizaciones tardías dentro del mismo segundo pueden omitirse (tolerable para batch diario)

### JSON en Raw, Parquet en Refine
- Raw preserva la fidelidad de la fuente; sin transformación al escribir, lo que simplifica auditoría y reprocesamiento
- Parquet en Refine permite lecturas columnares para COPY INTO en Snowflake y para dbt

### External stage en Snowflake vs COPY directo
Usar un external stage en S3 mantiene los datos en S3 (menor costo), permite reprocesamiento sin re-ingesta y separa las responsabilidades de cómputo y almacenamiento.

### dbt Core vs dbt Cloud
Se usa dbt Core para evitar el costo de licencia de dbt Cloud en un proyecto de portafolio. En producción, dbt Cloud agrega orquestación, observabilidad y funcionalidades de equipo que justifican el costo.

---

## Mejoras futuras

- [ ] Agregar un DAG de Apache Airflow para orquestación completa (reemplazar scripts manuales)
- [ ] Implementar SCD Tipo 2 en `dim_customers` para seguimiento histórico
- [ ] Agregar contratos de datos (Great Expectations o paquete dbt expectations)
- [ ] Snowflake Dynamic Tables para refresco casi en tiempo real en la capa Consumer
- [ ] Estado remoto de Terraform en S3 + bloqueo con DynamoDB
- [ ] Pipeline CD con GitHub Actions para despliegues automatizados al mergear a main
- [ ] Alertas de costos via AWS Budgets (gestionado con Terraform)

---

## Notas de portafolio

### Qué destacar en CV/LinkedIn
- "Diseñé una plataforma ELT de extremo a extremo que procesa datos de e-commerce en capas Raw/Refine/Consumer sobre AWS"
- "Implementé ingesta batch incremental con Spring Batch logrando una latencia de carga diaria inferior a 30 minutos"
- "Desarrollé más de 15 modelos dbt con cobertura de tests completa que habilita analytics de autoservicio en Snowflake"
- "Provisioné toda la infraestructura cloud (AWS Batch, S3, ECR, IAM) mediante Terraform modular"

### Preguntas de entrevista que genera este proyecto
- Explica la estrategia de carga incremental — ¿cómo manejas datos que llegan tarde?
- ¿Por qué elegiste AWS Batch en lugar de Glue o Lambda para el paso de procesamiento?
- ¿Cómo maneja dbt los cambios de esquema? ¿Cuál es tu estrategia para cambios disruptivos?
- ¿Qué ocurre si el job de Spring Batch falla a mitad de ejecución? ¿Cómo garantizas idempotencia?
- ¿Cómo escalarías esto a 100 veces el volumen de datos?
- ¿Cómo gestionas los costos de Snowflake a medida que crecen los datos?

---

## Licencia

MIT
