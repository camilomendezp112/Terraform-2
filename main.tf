terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  # Asegúrate de tener configuradas tus credenciales de AWS
  region = var.aws_region
}

# -----------------------------------------------------------------------------
# Variables
# -----------------------------------------------------------------------------
variable "aws_region" {
  description = "Región de AWS donde se crearán los recursos"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nombre base para los recursos del proyecto"
  type        = string
  default     = "serverless_chat"
}

# -----------------------------------------------------------------------------
# Recurso 3: IAM Role y Políticas
# -----------------------------------------------------------------------------

# Rol de ejecución para la Lambda con la política base de Confianza
resource "aws_iam_role" "lambda_exec_role" {
  name = "${var.project_name}_lambda_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

# Adjuntar la política AWSLambdaBasicExecutionRole que permite escribir logs en CloudWatch
resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_exec_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# -----------------------------------------------------------------------------
# Recurso 1: Función AWS Lambda
# -----------------------------------------------------------------------------

resource "aws_lambda_function" "chat_lambda" {
  function_name = "${var.project_name}_lambda"

  # Se empaqueta desde lambda.zip tal como se requirió
  # Importante: El archivo lambda.zip debe existir en el mismo directorio antes de hacer terraform apply
  filename         = "lambda.zip"
  source_code_hash = filebase64sha256("lambda.zip")

  # El rol creado anteriormente
  role = aws_iam_role.lambda_exec_role.arn

  # El handler solicitado
  handler = "index.lambda_handler"
  
  # Versión de Python requerida (puede ser python3.9 o superior)
  runtime = "python3.11" 

  # Variable de entorno de la Lambda
  environment {
    variables = {
      API_KEY = "YOUR_API_KEY"
    }
  }
}

# -----------------------------------------------------------------------------
# Recurso 2: API Gateway (HTTP API)
# -----------------------------------------------------------------------------

# Creación de la API HTTP (no REST API)
resource "aws_apigatewayv2_api" "http_api" {
  name          = "${var.project_name}_http_api"
  protocol_type = "HTTP"
}

# Integración tipo AWS_PROXY entre el API Gateway y la Lambda
resource "aws_apigatewayv2_integration" "lambda_integration" {
  api_id = aws_apigatewayv2_api.http_api.id

  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.chat_lambda.invoke_arn
  
  # Recomendado usar payload_format_version = "2.0" para HTTP API
  payload_format_version = "2.0"
}

# Configuración de la ruta: POST /chat conectada a la integración
resource "aws_apigatewayv2_route" "chat_route" {
  api_id = aws_apigatewayv2_api.http_api.id

  # Método y endpoint exacto solicitado
  route_key = "POST /chat"
  target    = "integrations/${aws_apigatewayv2_integration.lambda_integration.id}"
}

# Un "Stage" (etapa) por defecto que activa el auto-deploy necesario para usar la URL
resource "aws_apigatewayv2_stage" "default_stage" {
  api_id      = aws_apigatewayv2_api.http_api.id
  name        = "$default"
  auto_deploy = true
}

# -----------------------------------------------------------------------------
# Permisos Adicionales: Permitir al API Gateway invocar a la Lambda
# -----------------------------------------------------------------------------

resource "aws_lambda_permission" "api_gw_invoke" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.chat_lambda.function_name
  principal     = "apigateway.amazonaws.com"

  # Esto limita la invocación estrictamente a esta API Gateway y ruta
  source_arn = "${aws_apigatewayv2_api.http_api.execution_arn}/*/*/chat"
}

# -----------------------------------------------------------------------------
# Output MUY IMPORTANTE: Imprimir la URL terminada con la ruta /chat
# -----------------------------------------------------------------------------

output "postman_endpoint_url" {
  description = "=== URL LISTA PARA PROBAR EN POSTMAN (Hacer un POST con un JSON) ==="
  value       = "${aws_apigatewayv2_api.http_api.api_endpoint}/chat"
}
