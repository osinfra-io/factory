FROM golang:1.27-alpine

# Create a non-root user for security purposes

RUN addgroup -S ${{values.component_id}} && adduser -S ${{values.component_id}} -G ${{values.component_id}}
USER ${{values.component_id}}

# Set the working directory inside the container

WORKDIR /app

# Pre-copy/cache go.mod for pre-downloading dependencies and only re-downloading them in subsequent builds if they change

COPY go.mod ./
RUN go mod download && go mod verify

# Copy the source code. Note the slash at the end, as explained in
# https://docs.docker.com/reference/dockerfile/#copy

COPY cmd/ /app/cmd/
COPY internal/ /app/internal/

# Build the application

RUN GOOS=linux CGO_ENABLED=0 go build -v -o main cmd/http/main.go

# Expose the port your application listens on

EXPOSE 8080

# Define the command to run your application

CMD ["./main"]
